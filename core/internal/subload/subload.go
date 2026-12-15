package subload

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"math"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"

	"chroxy-core/internal/spec"
	"chroxy-core/internal/subparse"
)

// Options controls subscription downloading, caching, and parallel TCP RTT probing.
type Options struct {
	URL          string
	FilePath     string
	CacheFile    string
	ClashAPI     string
	Secret       string
	Ping         bool
	IncludeRaw   bool
	HTTPTimeout  time.Duration
	PingTimeout  time.Duration
	PingBudget   time.Duration
	MaxPingNodes int
	Concurrency  int
}

// NodeEntry represents one parsed subscription node with optional measured delay.
type NodeEntry struct {
	Tag     string `json:"tag"`
	DelayMs *int   `json:"delay_ms,omitempty"`
	Label   string `json:"label"`
}

// Result is the JSON output of `chroxy-core load-sub`.
type Result struct {
	Tags            []string    `json:"tags"`
	Nodes           []NodeEntry `json:"nodes"`
	PingedCount     int         `json:"pinged_count"`
	FromCache       bool        `json:"from_cache"`
	RawSubscription string      `json:"raw_subscription,omitempty"`
}

func downloadWithUAFallback(ctx context.Context, s *spec.Spec, subURL string, timeout time.Duration) (string, *subparse.Result, error) {
	if timeout <= 0 {
		timeout = 20 * time.Second
	}
	uas := []string{
		"sing-box/" + s.SingBoxVersion,
		"Chroxy/" + s.AppVersion,
	}
	client := &http.Client{Timeout: timeout}
	var lastErr error
	for _, ua := range uas {
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, subURL, nil)
		if err != nil {
			return "", nil, fmt.Errorf("некорректная ссылка подписки: %w", err)
		}
		req.Header.Set("User-Agent", ua)
		resp, err := client.Do(req)
		if err != nil {
			lastErr = err
			continue
		}
		body, readErr := io.ReadAll(io.LimitReader(resp.Body, 8*1024*1024))
		_ = resp.Body.Close()
		if readErr != nil {
			lastErr = readErr
			continue
		}
		if resp.StatusCode < 200 || resp.StatusCode >= 300 {
			lastErr = fmt.Errorf("HTTP %d", resp.StatusCode)
			continue
		}
		text := string(body)
		if strings.TrimSpace(text) == "" {
			lastErr = fmt.Errorf("пустой ответ подписки")
			continue
		}
		parsed, parseErr := subparse.ParseSubscription(s, text, subparse.ParseOptions{UseDefaultFilter: true})
		if parseErr == nil && len(parsed.Outbounds) > 0 {
			return text, parsed, nil
		}
		if parseErr != nil {
			lastErr = parseErr
		} else {
			lastErr = fmt.Errorf("в подписке не найдено ни одного рабочего узла")
		}
	}
	if lastErr == nil {
		lastErr = fmt.Errorf("не удалось скачать или разобрать подписку")
	}
	return "", nil, fmt.Errorf("не удалось скачать или разобрать подписку: %w", lastErr)
}

func fetchClashDelays(ctx context.Context, clashAPI, secret string) map[string]int {
	delays := make(map[string]int)
	base := strings.TrimRight(strings.TrimSpace(clashAPI), "/")
	if base == "" || strings.TrimSpace(secret) == "" {
		return delays
	}
	reqCtx, cancel := context.WithTimeout(ctx, 2*time.Second)
	defer cancel()
	req, err := http.NewRequestWithContext(reqCtx, http.MethodGet, base+"/proxies", nil)
	if err != nil {
		return delays
	}
	req.Header.Set("Authorization", "Bearer "+secret)
	resp, err := (&http.Client{Timeout: 2 * time.Second}).Do(req)
	if err != nil {
		return delays
	}
	defer func() { _ = resp.Body.Close() }()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return delays
	}
	var payload struct {
		Proxies map[string]struct {
			History []struct {
				Delay int `json:"delay"`
			} `json:"history"`
		} `json:"proxies"`
	}
	if err := json.NewDecoder(io.LimitReader(resp.Body, 4*1024*1024)).Decode(&payload); err != nil {
		return delays
	}
	for tag, item := range payload.Proxies {
		if len(item.History) > 0 {
			if d := item.History[len(item.History)-1].Delay; d > 0 {
				delays[tag] = d
			}
		}
	}
	return delays
}

func probeTCPRTT(ctx context.Context, host string, port int, timeout time.Duration) (int, bool) {
	if host == "" || port <= 0 || port > 65535 {
		return 0, false
	}
	addr := net.JoinHostPort(host, strconv.Itoa(port))
	dialer := &net.Dialer{Timeout: timeout}
	start := time.Now()
	conn, err := dialer.DialContext(ctx, "tcp", addr)
	if err != nil {
		return 0, false
	}
	_ = conn.Close()
	ms := int(time.Since(start).Milliseconds())
	if ms < 1 {
		ms = 1
	}
	return ms, true
}

func writeCacheAtomic(path string, content string) {
	dir := filepath.Dir(path)
	if dir != "" && dir != "." {
		if err := os.MkdirAll(dir, 0o750); err != nil {
			return
		}
	}
	tmp, err := os.CreateTemp(dir, ".sub-cache-*.tmp")
	if err != nil {
		return
	}
	tmpName := tmp.Name()
	defer func() { _ = os.Remove(tmpName) }()
	if _, err := tmp.WriteString(content); err != nil {
		_ = tmp.Close()
		return
	}
	_ = tmp.Chmod(0o600)
	if err := tmp.Close(); err != nil {
		return
	}
	_ = os.Rename(tmpName, path)
}

func extractServerPort(ob subparse.Outbound) (string, int) {
	host, _ := ob["server"].(string)
	host = strings.TrimSpace(host)
	var port int
	switch v := ob["server_port"].(type) {
	case int:
		port = v
	case int64:
		port = int(v)
	case float64:
		port = int(v)
	}
	return host, port
}

// Load downloads (or reads from file/cache), parses, and optionally TCP-pings subscription nodes.
func Load(ctx context.Context, s *spec.Spec, opts Options) (*Result, error) {
	var (
		rawSub    string
		parsed    *subparse.Result
		fromCache bool
	)

	if fp := strings.TrimSpace(opts.FilePath); fp != "" {
		data, err := os.ReadFile(fp)
		if err != nil {
			return nil, fmt.Errorf("не удалось прочитать файл подписки %s: %w", fp, err)
		}
		rawSub = string(data)
		var parseErr error
		parsed, parseErr = subparse.ParseSubscription(s, rawSub, subparse.ParseOptions{UseDefaultFilter: true})
		if parseErr != nil {
			return nil, parseErr
		}
	} else if u := strings.TrimSpace(opts.URL); u != "" {
		dlRaw, dlParsed, dlErr := downloadWithUAFallback(ctx, s, u, opts.HTTPTimeout)
		if dlErr == nil {
			rawSub = dlRaw
			parsed = dlParsed
			if cf := strings.TrimSpace(opts.CacheFile); cf != "" {
				writeCacheAtomic(cf, rawSub)
			}
		} else if cf := strings.TrimSpace(opts.CacheFile); cf != "" {
			cachedBytes, readErr := os.ReadFile(cf)
			if readErr == nil && strings.TrimSpace(string(cachedBytes)) != "" {
				rawSub = string(cachedBytes)
				cParsed, parseErr := subparse.ParseSubscription(s, rawSub, subparse.ParseOptions{UseDefaultFilter: true})
				if parseErr == nil && len(cParsed.Outbounds) > 0 {
					parsed = cParsed
					fromCache = true
				}
			}
			if parsed == nil {
				return nil, dlErr
			}
		} else {
			return nil, dlErr
		}
	} else {
		return nil, fmt.Errorf("укажите --url или --file для load-sub")
	}

	if parsed == nil || len(parsed.Outbounds) == 0 {
		return nil, fmt.Errorf("в подписке не найдено ни одного рабочего узла")
	}

	type row struct {
		idx   int
		tag   string
		delay int
		hasD  bool
	}
	type probeTarget struct {
		rowIdx int
		host   string
		port   int
	}

	clashDelays := map[string]int{}
	if opts.Ping {
		clashDelays = fetchClashDelays(ctx, opts.ClashAPI, opts.Secret)
	}

	maxPing := opts.MaxPingNodes
	if maxPing <= 0 {
		maxPing = 60
	}
	rows := make([]row, 0, len(parsed.Outbounds))
	targets := make([]probeTarget, 0, len(parsed.Outbounds))

	for i, ob := range parsed.Outbounds {
		tag, _ := ob["tag"].(string)
		if tag == "" {
			continue
		}
		if d, ok := clashDelays[tag]; ok && d > 0 {
			rows = append(rows, row{idx: i, tag: tag, delay: d, hasD: true})
			continue
		}
		rIdx := len(rows)
		rows = append(rows, row{idx: i, tag: tag, delay: math.MaxInt, hasD: false})
		if opts.Ping && len(targets) < maxPing {
			host, port := extractServerPort(ob)
			if host != "" && port > 0 {
				targets = append(targets, probeTarget{rowIdx: rIdx, host: host, port: port})
			}
		}
	}

	if opts.Ping && len(targets) > 0 {
		pingTimeout := opts.PingTimeout
		if pingTimeout <= 0 {
			pingTimeout = 1400 * time.Millisecond
		}
		budget := opts.PingBudget
		if budget <= 0 {
			budget = 8 * time.Second
		}
		conc := opts.Concurrency
		if conc <= 0 {
			conc = 16
		}
		pCtx, cancel := context.WithTimeout(ctx, budget)
		defer cancel()

		sem := make(chan struct{}, conc)
		var mu sync.Mutex
		var wg sync.WaitGroup
		for _, tgt := range targets {
			wg.Add(1)
			go func(t probeTarget) {
				defer wg.Done()
				select {
				case sem <- struct{}{}:
				case <-pCtx.Done():
					return
				}
				defer func() { <-sem }()
				if ms, ok := probeTCPRTT(pCtx, t.host, t.port, pingTimeout); ok {
					mu.Lock()
					rows[t.rowIdx].delay = ms
					rows[t.rowIdx].hasD = true
					mu.Unlock()
				}
			}(tgt)
		}
		wg.Wait()
	}

	if opts.Ping {
		sort.Slice(rows, func(i, j int) bool {
			if rows[i].delay != rows[j].delay {
				return rows[i].delay < rows[j].delay
			}
			return rows[i].idx < rows[j].idx
		})
	}

	tags := make([]string, 0, len(rows))
	outNodes := make([]NodeEntry, 0, len(rows))
	pinged := 0
	for _, r := range rows {
		tags = append(tags, r.tag)
		entry := NodeEntry{Tag: r.tag, Label: r.tag}
		if r.hasD && r.delay > 0 && r.delay < math.MaxInt {
			dv := r.delay
			entry.DelayMs = &dv
			entry.Label = fmt.Sprintf("%s · %d мс", r.tag, dv)
			pinged++
		}
		outNodes = append(outNodes, entry)
	}

	res := &Result{
		Tags:        tags,
		Nodes:       outNodes,
		PingedCount: pinged,
		FromCache:   fromCache,
	}
	if opts.IncludeRaw {
		res.RawSubscription = rawSub
	}
	return res, nil
}
