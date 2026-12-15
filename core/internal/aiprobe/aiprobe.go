package aiprobe

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/url"
	"sort"
	"strings"
	"sync"
	"time"

	"chroxy-core/internal/spec"
)

// Endpoints allows overriding probe URLs (defaults to real production endpoints).
type Endpoints struct {
	GeminiApp       string
	ClaudeTrace     string
	ClaudeAPI       string
	ChatGPTTrace    string
	ChatGPTAPI      string
	CursorTrace     string
	CursorAPI       string
	PerplexityTrace string
	PerplexityAPI   string
}

// DefaultEndpoints returns the production probe URLs for all 5 AI services.
func DefaultEndpoints() Endpoints {
	return Endpoints{
		GeminiApp:       "https://gemini.google.com/app",
		ClaudeTrace:     "https://claude.ai/cdn-cgi/trace",
		ClaudeAPI:       "https://api.anthropic.com/v1/models",
		ChatGPTTrace:    "https://chatgpt.com/cdn-cgi/trace",
		ChatGPTAPI:      "https://api.openai.com/v1/models",
		CursorTrace:     "https://cursor.com/cdn-cgi/trace",
		CursorAPI:       "https://api2.cursor.sh/",
		PerplexityTrace: "https://www.perplexity.ai/cdn-cgi/trace",
		PerplexityAPI:   "https://api.perplexity.ai/chat/completions",
	}
}

// ProbeOptions configures HTTP/Clash parameters for probe-ai and auto-pick-ai.
type ProbeOptions struct {
	ClashAPI     string
	Secret       string
	ProxyURL     string
	Timeout      time.Duration
	SwitchSettle time.Duration
	Endpoints    *Endpoints
}

// ServiceProbeResult describes the probe outcome for one AI service.
type ServiceProbeResult struct {
	Service      string `json:"service"`
	Label        string `json:"label"`
	SelectorTag  string `json:"selector_tag"`
	OK           bool   `json:"ok"`
	Detail       string `json:"detail"`
	Country      string `json:"country,omitempty"`
	IP           string `json:"ip,omitempty"`
	HTTPStatus   int    `json:"http_status,omitempty"`
	DurationMs   int64  `json:"duration_ms"`
	NetworkError bool   `json:"network_error"`
	Group        string `json:"group,omitempty"`
	ActiveNode   string `json:"active_node,omitempty"`
}

// ProbeResponse is the JSON output of `chroxy-core probe-ai`.
type ProbeResponse struct {
	Service string               `json:"service"`
	OK      bool                 `json:"ok"`
	Detail  string               `json:"detail,omitempty"`
	AllOK   bool                 `json:"all_ok"`
	Results []ServiceProbeResult `json:"results"`
}

// PickCleanResult is the JSON output for picking a clean node for one AI service.
type PickCleanResult struct {
	Found       bool    `json:"found"`
	SelectedTag *string `json:"selected_tag"`
	TargetGroup string  `json:"target_group"`
	TestedCount int     `json:"tested_count"`
	Detail      string  `json:"detail"`
	Service     string  `json:"service"`
}

// AutoPickItem summarizes one service in `auto-pick-ai --service all`.
type AutoPickItem struct {
	Service string  `json:"service"`
	Label   string  `json:"label"`
	Status  string  `json:"status"` // "ok" | "picked" | "failed" | "skipped_manual"
	Node    *string `json:"node"`
	Detail  string  `json:"detail"`
}

// AutoPickAllResult is the JSON output for `auto-pick-ai --service all`.
type AutoPickAllResult struct {
	Items   []AutoPickItem `json:"items"`
	Summary string         `json:"summary"`
	Picked  []string       `json:"picked"`
	Failed  []string       `json:"failed"`
	Aborted bool           `json:"aborted"`
}

// AutoPickOptions configures auto-pick-ai.
type AutoPickOptions struct {
	ProbeOptions
	BudgetSec              int
	MaxCandidates          int
	MaxConsecutiveTimeouts int
	PreferFirstTags        []string
	ManualServices         map[string]string
}

var canonicalAllOrder = []string{"gemini", "claude", "chatgpt", "cursor", "perplexity"}

func normalizeClashAPI(raw string) string {
	s := strings.TrimSpace(raw)
	if s == "" {
		return ""
	}
	if !strings.HasPrefix(s, "http://") && !strings.HasPrefix(s, "https://") {
		s = "http://" + s
	}
	return strings.TrimRight(s, "/")
}

func newHTTPClient(proxyURL string, timeout time.Duration, followRedirects bool) (*http.Client, error) {
	if timeout <= 0 {
		timeout = 7 * time.Second
	}
	tr := &http.Transport{
		DialContext: (&net.Dialer{
			Timeout:   timeout,
			KeepAlive: 15 * time.Second,
		}).DialContext,
		TLSHandshakeTimeout:   timeout,
		ResponseHeaderTimeout: timeout,
		DisableKeepAlives:     true,
	}
	if strings.TrimSpace(proxyURL) != "" {
		pu, err := url.Parse(strings.TrimSpace(proxyURL))
		if err != nil {
			return nil, fmt.Errorf("некорректный --proxy %q: %w", proxyURL, err)
		}
		tr.Proxy = http.ProxyURL(pu)
	} else {
		// Bypass system/env HTTP_PROXY so traffic goes directly through TUN as intended.
		tr.Proxy = nil
	}
	client := &http.Client{
		Transport: tr,
		Timeout:   timeout,
	}
	if !followRedirects {
		client.CheckRedirect = func(*http.Request, []*http.Request) error {
			return http.ErrUseLastResponse
		}
	}
	return client, nil
}

func isTimeoutErr(err error) bool {
	if err == nil {
		return false
	}
	if errors.Is(err, context.DeadlineExceeded) {
		return true
	}
	var netErr net.Error
	if errors.As(err, &netErr) && netErr.Timeout() {
		return true
	}
	low := strings.ToLower(err.Error())
	return strings.Contains(low, "timeout") || strings.Contains(low, "deadline exceeded")
}

// ResolveServiceTarget resolves "all" or any service ID/alias from spec.json.
func ResolveServiceTarget(s *spec.Spec, raw string) ([]spec.AiService, bool, error) {
	q := strings.ToLower(strings.TrimSpace(raw))
	if q == "" || q == "all" {
		out := make([]spec.AiService, 0, len(canonicalAllOrder))
		seen := make(map[string]struct{}, len(canonicalAllOrder))
		for _, id := range canonicalAllOrder {
			if svc, ok := s.FindAiService(id); ok {
				out = append(out, *svc)
				seen[svc.ID] = struct{}{}
			}
		}
		for _, svc := range s.AiServices {
			if _, ok := seen[svc.ID]; !ok {
				out = append(out, svc)
			}
		}
		return out, true, nil
	}
	svc, ok := s.FindAiService(q)
	if !ok {
		return nil, false, fmt.Errorf("неизвестный ИИ-сервис %q (допустимы: claude, chatgpt, gemini, cursor, perplexity, all)", raw)
	}
	return []spec.AiService{*svc}, false, nil
}

func (ep Endpoints) mergeDefaults() Endpoints {
	def := DefaultEndpoints()
	if ep.GeminiApp == "" {
		ep.GeminiApp = def.GeminiApp
	}
	if ep.ClaudeTrace == "" {
		ep.ClaudeTrace = def.ClaudeTrace
	}
	if ep.ClaudeAPI == "" {
		ep.ClaudeAPI = def.ClaudeAPI
	}
	if ep.ChatGPTTrace == "" {
		ep.ChatGPTTrace = def.ChatGPTTrace
	}
	if ep.ChatGPTAPI == "" {
		ep.ChatGPTAPI = def.ChatGPTAPI
	}
	if ep.CursorTrace == "" {
		ep.CursorTrace = def.CursorTrace
	}
	if ep.CursorAPI == "" {
		ep.CursorAPI = def.CursorAPI
	}
	if ep.PerplexityTrace == "" {
		ep.PerplexityTrace = def.PerplexityTrace
	}
	if ep.PerplexityAPI == "" {
		ep.PerplexityAPI = def.PerplexityAPI
	}
	return ep
}

func fetchCFTrace(ctx context.Context, client *http.Client, traceURL string) (ip, loc string, status int, err error) {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, traceURL, nil)
	if err != nil {
		return "", "", 0, err
	}
	req.Header.Set("User-Agent", "curl/8.7.1")
	resp, err := client.Do(req)
	if err != nil {
		return "", "", 0, err
	}
	defer func() { _ = resp.Body.Close() }()
	bodyBytes, _ := io.ReadAll(io.LimitReader(resp.Body, 32*1024))
	if resp.StatusCode >= 200 && resp.StatusCode < 300 {
		for _, line := range strings.Split(string(bodyBytes), "\n") {
			line = strings.TrimSpace(line)
			if strings.HasPrefix(line, "ip=") {
				ip = strings.TrimSpace(line[3:])
			} else if strings.HasPrefix(line, "loc=") {
				loc = strings.TrimSpace(line[4:])
			}
		}
	}
	return ip, loc, resp.StatusCode, nil
}

// ProbeOne executes a region/access probe for a single AI service.
func ProbeOne(ctx context.Context, s *spec.Spec, svc spec.AiService, opts ProbeOptions) ServiceProbeResult {
	t0 := time.Now()
	ep := DefaultEndpoints()
	if opts.Endpoints != nil {
		ep = opts.Endpoints.mergeDefaults()
	}
	timeout := opts.Timeout
	if timeout <= 0 {
		timeout = 7 * time.Second
	}
	ua := "Chroxy/" + s.AppVersion

	res := ServiceProbeResult{
		Service:     svc.ID,
		Label:       svc.Label,
		SelectorTag: svc.SelectorTag,
	}

	defer func() {
		res.DurationMs = time.Since(t0).Milliseconds()
		if res.DurationMs < 0 {
			res.DurationMs = 0
		}
	}()

	if svc.ID == "gemini" {
		client, err := newHTTPClient(opts.ProxyURL, timeout, false)
		if err != nil {
			res.Detail = err.Error()
			res.NetworkError = true
			return res
		}
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, ep.GeminiApp, nil)
		if err != nil {
			res.Detail = "Google AI: нет ответа"
			res.NetworkError = true
			return res
		}
		req.Header.Set("User-Agent", "Mozilla/5.0")
		resp, err := client.Do(req)
		if err != nil {
			res.NetworkError = true
			if isTimeoutErr(err) {
				res.Detail = "Google AI: таймаут проверки"
			} else {
				res.Detail = "Google AI: нет ответа"
			}
			return res
		}
		defer func() { _ = resp.Body.Close() }()
		_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
		res.HTTPStatus = resp.StatusCode
		if resp.StatusCode == http.StatusOK {
			res.OK = true
			res.Detail = "Google AI: OK"
			return res
		}
		if resp.StatusCode >= 300 && resp.StatusCode < 400 {
			loc := strings.ToLower(resp.Header.Get("Location"))
			if strings.Contains(loc, "/faq") ||
				strings.Contains(loc, "/unsupported") ||
				strings.Contains(loc, "not-available") ||
				strings.Contains(loc, "unavailable") ||
				strings.Contains(loc, "available-regions") {
				res.OK = false
				res.Detail = "Google AI: регион отклонён (часто РФ-метка узла)"
				return res
			}
			res.OK = true
			res.Detail = "Google AI: OK"
			return res
		}
		if resp.StatusCode == http.StatusForbidden || resp.StatusCode == http.StatusUnavailableForLegalReasons {
			res.OK = false
			res.Detail = fmt.Sprintf("Google AI: отклонён по региону (HTTP %d)", resp.StatusCode)
			return res
		}
		res.OK = true
		res.Detail = "Google AI: OK"
		return res
	}

	var (
		title     string
		traceURL  string
		apiURL    string
		strict451 bool
	)
	switch svc.ID {
	case "claude":
		title = "Claude"
		traceURL = ep.ClaudeTrace
		apiURL = ep.ClaudeAPI
	case "chatgpt":
		title = "ChatGPT"
		traceURL = ep.ChatGPTTrace
		apiURL = ep.ChatGPTAPI
	case "cursor":
		title = "Cursor"
		traceURL = ep.CursorTrace
		apiURL = ep.CursorAPI
		strict451 = true
	case "perplexity":
		title = "Perplexity"
		traceURL = ep.PerplexityTrace
		apiURL = ep.PerplexityAPI
		strict451 = true
	default:
		res.Detail = fmt.Sprintf("%s: неизвестный сервис", svc.Label)
		return res
	}

	traceTimeout := timeout
	if traceTimeout > 3*time.Second {
		traceTimeout = 3 * time.Second
	}
	traceClient, err := newHTTPClient(opts.ProxyURL, traceTimeout, true)
	if err != nil {
		res.Detail = err.Error()
		res.NetworkError = true
		return res
	}
	ip, loc, traceStatus, err := fetchCFTrace(ctx, traceClient, traceURL)
	if err != nil || traceStatus == 0 {
		res.NetworkError = true
		if isTimeoutErr(err) {
			res.Detail = title + ": таймаут проверки"
		} else {
			res.Detail = title + ": нет ответа"
		}
		return res
	}
	res.IP = ip
	res.Country = strings.ToUpper(loc)
	if loc != "" && s.IsBlockedAiCountry(loc) {
		res.OK = false
		res.HTTPStatus = traceStatus
		res.Detail = fmt.Sprintf("%s: неподдерживаемый регион (%s)", title, res.Country)
		return res
	}

	apiClient, err := newHTTPClient(opts.ProxyURL, timeout, true)
	if err != nil {
		res.Detail = err.Error()
		res.NetworkError = true
		return res
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, apiURL, nil)
	if err != nil {
		res.NetworkError = true
		res.Detail = title + ": нет ответа"
		return res
	}
	req.Header.Set("User-Agent", ua)
	resp, err := apiClient.Do(req)
	if err != nil {
		res.NetworkError = true
		if isTimeoutErr(err) {
			res.Detail = title + ": таймаут проверки"
		} else {
			res.Detail = title + ": нет ответа"
		}
		return res
	}
	defer func() { _ = resp.Body.Close() }()
	bodyBytes, _ := io.ReadAll(io.LimitReader(resp.Body, 64*1024))
	res.HTTPStatus = resp.StatusCode

	if resp.StatusCode == http.StatusForbidden || resp.StatusCode == http.StatusUnavailableForLegalReasons {
		bodyLow := strings.ToLower(string(bodyBytes))
		blocked := !strings.Contains(bodyLow, "just a moment")
		if strict451 && resp.StatusCode == http.StatusUnavailableForLegalReasons {
			blocked = true
		}
		if blocked {
			res.OK = false
			res.Detail = fmt.Sprintf("%s: регион/IP отклонён (HTTP %d)", title, resp.StatusCode)
			return res
		}
	}

	res.OK = true
	res.Detail = title + ": OK"
	return res
}

// Probe runs AI access probes for one service or all 5 services concurrently.
func Probe(ctx context.Context, s *spec.Spec, service string, opts ProbeOptions) (*ProbeResponse, error) {
	services, isAll, err := ResolveServiceTarget(s, service)
	if err != nil {
		return nil, err
	}

	// Optionally query Clash API concurrently to attach active node metadata.
	var (
		clashProxies map[string]clashProxyInfo
		clashWg      sync.WaitGroup
	)
	if base := normalizeClashAPI(opts.ClashAPI); base != "" {
		clashWg.Add(1)
		go func() {
			defer clashWg.Done()
			if px, cErr := fetchClashProxies(ctx, base, opts.Secret, 2*time.Second); cErr == nil {
				clashProxies = px
			}
		}()
	}

	results := make([]ServiceProbeResult, len(services))
	var wg sync.WaitGroup
	for i, svc := range services {
		wg.Add(1)
		go func(idx int, target spec.AiService) {
			defer wg.Done()
			results[idx] = ProbeOne(ctx, s, target, opts)
		}(i, svc)
	}
	wg.Wait()
	clashWg.Wait()

	allOK := len(results) > 0
	for i := range results {
		if !results[i].OK {
			allOK = false
		}
		if clashProxies != nil {
			grp, active := resolveActiveGroupNode(clashProxies, results[i].SelectorTag)
			results[i].Group = grp
			results[i].ActiveNode = active
		}
	}

	resp := &ProbeResponse{
		Service: "all",
		OK:      allOK,
		AllOK:   allOK,
		Results: results,
	}
	if !isAll && len(results) == 1 {
		resp.Service = results[0].Service
		resp.OK = results[0].OK
		resp.Detail = results[0].Detail
	}
	return resp, nil
}

// ---- Clash API helpers ----

type clashProxyHistory struct {
	Delay int `json:"delay"`
}

type clashProxyInfo struct {
	All     []string            `json:"all"`
	Now     string              `json:"now"`
	History []clashProxyHistory `json:"history"`
}

type clashProxiesPayload struct {
	Proxies map[string]clashProxyInfo `json:"proxies"`
}

func fetchClashProxies(ctx context.Context, baseURL, secret string, timeout time.Duration) (map[string]clashProxyInfo, error) {
	client, err := newHTTPClient("", timeout, true)
	if err != nil {
		return nil, err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, baseURL+"/proxies", nil)
	if err != nil {
		return nil, err
	}
	if strings.TrimSpace(secret) != "" {
		req.Header.Set("Authorization", "Bearer "+strings.TrimSpace(secret))
	}
	resp, err := client.Do(req)
	if err != nil {
		return nil, err
	}
	defer func() { _ = resp.Body.Close() }()
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return nil, fmt.Errorf("Clash API HTTP %d", resp.StatusCode)
	}
	var payload clashProxiesPayload
	if err := json.NewDecoder(resp.Body).Decode(&payload); err != nil {
		return nil, err
	}
	if payload.Proxies == nil {
		return nil, fmt.Errorf("пустой ответ Clash API")
	}
	return payload.Proxies, nil
}

func switchClashNode(ctx context.Context, baseURL, secret, group, tag string, timeout time.Duration) error {
	client, err := newHTTPClient("", timeout, true)
	if err != nil {
		return err
	}
	body, err := json.Marshal(map[string]string{"name": tag})
	if err != nil {
		return err
	}
	u := baseURL + "/proxies/" + url.PathEscape(group)
	req, err := http.NewRequestWithContext(ctx, http.MethodPut, u, bytes.NewReader(body))
	if err != nil {
		return err
	}
	req.Header.Set("Content-Type", "application/json")
	if strings.TrimSpace(secret) != "" {
		req.Header.Set("Authorization", "Bearer "+strings.TrimSpace(secret))
	}
	resp, err := client.Do(req)
	if err != nil {
		return err
	}
	defer func() { _ = resp.Body.Close() }()
	_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 4096))
	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return fmt.Errorf("Clash API вернул код %d", resp.StatusCode)
	}
	return nil
}

func resolveActiveGroupNode(proxies map[string]clashProxyInfo, preferredGroup string) (string, string) {
	group := preferredGroup
	if _, ok := proxies[group]; !ok {
		if _, ok := proxies["AI"]; ok {
			group = "AI"
		} else if _, ok := proxies["VPN"]; ok {
			group = "VPN"
		} else {
			return "", ""
		}
	}
	now := proxies[group].Now
	if now == "AI-GEMINI-auto" || now == "VPN-auto" {
		if sub, ok := proxies[now]; ok && sub.Now != "" {
			return group, sub.Now
		}
	}
	return group, now
}

func svcDisplayTitle(svc spec.AiService) string {
	if svc.ID == "gemini" {
		return "Google AI"
	}
	return svc.Label
}

// PickCleanNode finds and selects a working non-geoblocked Clash outbound for a single AI service.
func PickCleanNode(ctx context.Context, s *spec.Spec, rawService string, opts AutoPickOptions) (*PickCleanResult, error) {
	services, isAll, err := ResolveServiceTarget(s, rawService)
	if err != nil {
		return nil, err
	}
	if isAll || len(services) != 1 {
		return nil, fmt.Errorf("PickCleanNode требует конкретный сервис, а не 'all'")
	}
	svc := services[0]
	svcTitle := svcDisplayTitle(svc)

	base := normalizeClashAPI(opts.ClashAPI)
	if base == "" {
		return nil, fmt.Errorf("Clash API не настроен.")
	}
	proxies, err := fetchClashProxies(ctx, base, opts.Secret, 4*time.Second)
	if err != nil {
		return nil, fmt.Errorf("Clash API не отвечает — проверьте, что туннель Chroxy запущен.")
	}

	targetGroup := svc.SelectorTag
	if _, ok := proxies[targetGroup]; !ok {
		if _, ok := proxies["AI"]; ok {
			targetGroup = "AI"
		} else {
			targetGroup = "VPN"
		}
	}
	grpObj, ok := proxies[targetGroup]
	if !ok || len(grpObj.All) == 0 {
		return nil, fmt.Errorf("Группа %s не найдена в Clash API.", targetGroup)
	}

	origNow := grpObj.Now
	resolvedCurrent := origNow
	if origNow == "AI-GEMINI-auto" || origNow == "VPN-auto" {
		if sub, exists := proxies[origNow]; exists && sub.Now != "" {
			resolvedCurrent = sub.Now
		}
	}

	delayOf := func(tag string) int {
		if item, exists := proxies[tag]; exists && len(item.History) > 0 {
			if d := item.History[len(item.History)-1].Delay; d > 0 {
				return d
			}
		}
		return 999999
	}

	excRe := s.DefaultExcludeRegex()
	rawPool := make([]string, 0, len(grpObj.All))
	poolSet := make(map[string]struct{}, len(grpObj.All))
	for _, t := range grpObj.All {
		if t == "VPN-auto" || t == "AI-GEMINI-auto" {
			continue
		}
		if excRe != nil && excRe.MatchString(t) {
			continue
		}
		if _, dup := poolSet[t]; !dup {
			poolSet[t] = struct{}{}
			rawPool = append(rawPool, t)
		}
	}

	prefRe := s.AiPreferredRegex()
	if svc.ID == "gemini" {
		prefRe = s.GooglePreferredRegex()
	}
	var prefTags, restTags []string
	for _, t := range rawPool {
		if prefRe != nil && prefRe.MatchString(t) {
			prefTags = append(prefTags, t)
		} else {
			restTags = append(restTags, t)
		}
	}
	sortByDelay := func(slice []string) {
		sort.Slice(slice, func(i, j int) bool {
			di, dj := delayOf(slice[i]), delayOf(slice[j])
			if di != dj {
				return di < dj
			}
			return slice[i] < slice[j]
		})
	}
	sortByDelay(prefTags)
	sortByDelay(restTags)

	maxCandidates := opts.MaxCandidates
	if maxCandidates <= 0 {
		maxCandidates = 20
	}
	maxTimeouts := opts.MaxConsecutiveTimeouts
	if maxTimeouts <= 0 {
		maxTimeouts = 3
	}
	settle := opts.SwitchSettle
	if settle == 0 {
		settle = 200 * time.Millisecond
	}

	candidates := make([]string, 0, len(rawPool))
	candSeen := make(map[string]struct{}, len(rawPool))
	addCand := func(t string) {
		if t == "" {
			return
		}
		if _, inPool := poolSet[t]; !inPool {
			return
		}
		if _, dup := candSeen[t]; !dup {
			candSeen[t] = struct{}{}
			candidates = append(candidates, t)
		}
	}
	addCand(resolvedCurrent)
	for _, pt := range opts.PreferFirstTags {
		addCand(pt)
	}
	for _, t := range prefTags {
		addCand(t)
	}
	for _, t := range restTags {
		addCand(t)
	}
	if len(candidates) > maxCandidates {
		candidates = candidates[:maxCandidates]
	}

	var deadline time.Time
	if opts.BudgetSec > 0 {
		deadline = time.Now().Add(time.Duration(opts.BudgetSec) * time.Second)
	} else if ctxDL, ok := ctx.Deadline(); ok {
		deadline = ctxDL
	}

	tested := 0
	consecutiveTimeouts := 0
	lastSwitched := ""
	stoppedByTimeouts := false

	for _, cand := range candidates {
		if !deadline.IsZero() && time.Now().After(deadline) {
			break
		}
		needSwitch := tested != 0 || cand != origNow
		if needSwitch {
			if err := switchClashNode(ctx, base, opts.Secret, targetGroup, cand, 4*time.Second); err != nil {
				consecutiveTimeouts++
				if consecutiveTimeouts >= maxTimeouts {
					stoppedByTimeouts = true
					break
				}
				continue
			}
			lastSwitched = cand
			if settle > 0 {
				select {
				case <-ctx.Done():
					break
				case <-time.After(settle):
				}
			}
		}
		tested++

		probeTimeout := opts.Timeout
		if probeTimeout <= 0 {
			probeTimeout = 4 * time.Second
		}
		if !deadline.IsZero() {
			rem := time.Until(deadline)
			if rem < 1500*time.Millisecond {
				rem = 1500 * time.Millisecond
			}
			if rem < probeTimeout {
				probeTimeout = rem
			}
		}
		pOpts := opts.ProbeOptions
		pOpts.Timeout = probeTimeout
		pr := ProbeOne(ctx, s, svc, pOpts)
		if pr.OK && strings.Contains(pr.Detail, "OK") {
			sel := cand
			return &PickCleanResult{
				Found:       true,
				SelectedTag: &sel,
				TargetGroup: targetGroup,
				TestedCount: tested,
				Detail:      fmt.Sprintf("Подобран чистый узел для %s: %s (проверено узлов: %d)", svcTitle, cand, tested),
				Service:     svc.ID,
			}, nil
		}
		if pr.NetworkError {
			consecutiveTimeouts++
			if consecutiveTimeouts >= maxTimeouts {
				stoppedByTimeouts = true
				break
			}
		} else {
			consecutiveTimeouts = 0
		}
	}

	if origNow != "" && lastSwitched != "" && lastSwitched != origNow {
		_ = switchClashNode(ctx, base, opts.Secret, targetGroup, origNow, 3*time.Second)
	}

	var failDetail string
	if stoppedByTimeouts {
		failDetail = fmt.Sprintf("Нет ответа от узлов (%d таймаута подряд) — подбор для %s остановлен.", maxTimeouts, svcTitle)
	} else if !deadline.IsZero() && time.Now().After(deadline) {
		failDetail = fmt.Sprintf("Лимит времени автоподбора истёк для %s (проверено узлов: %d).", svcTitle, tested)
	} else {
		failDetail = fmt.Sprintf("Среди проверенных узлов (%d) %s не принял ни один без ограничения региона.", tested, svcTitle)
	}

	return &PickCleanResult{
		Found:       false,
		SelectedTag: nil,
		TargetGroup: targetGroup,
		TestedCount: tested,
		Detail:      failDetail,
		Service:     svc.ID,
	}, nil
}

// AutoPickAll probes all non-manual AI services in parallel, then sequentially picks
// clean nodes for any failing services within the shared time budget.
func AutoPickAll(ctx context.Context, s *spec.Spec, opts AutoPickOptions) (*AutoPickAllResult, error) {
	base := normalizeClashAPI(opts.ClashAPI)
	if base == "" {
		return nil, fmt.Errorf("Clash API не настроен.")
	}
	budgetSec := opts.BudgetSec
	if budgetSec <= 0 {
		budgetSec = 25
	}
	deadline := time.Now().Add(time.Duration(budgetSec) * time.Second)

	// Verify Clash API responds.
	clashReady := false
	for attempt := 0; attempt < 3; attempt++ {
		if _, err := fetchClashProxies(ctx, base, opts.Secret, 2*time.Second); err == nil {
			clashReady = true
			break
		}
		if time.Now().After(deadline) {
			break
		}
		time.Sleep(200 * time.Millisecond)
	}
	if !clashReady {
		return nil, fmt.Errorf("Clash API не отвечает — не удалось выполнить автоподбор для ИИ.")
	}

	allSvcs, _, _ := ResolveServiceTarget(s, "all")
	var autoSvcs []spec.AiService
	items := make([]AutoPickItem, 0, len(allSvcs))

	for _, svc := range allSvcs {
		if manualNode, isManual := opts.ManualServices[svc.ID]; isManual {
			n := manualNode
			items = append(items, AutoPickItem{
				Service: svc.ID,
				Label:   svc.Label,
				Status:  "skipped_manual",
				Node:    &n,
				Detail:  "ручной узел",
			})
			continue
		}
		autoSvcs = append(autoSvcs, svc)
	}

	// Parallel initial probes for all auto services.
	initialProbes := make(map[string]ServiceProbeResult, len(autoSvcs))
	if len(autoSvcs) > 0 {
		var (
			mu sync.Mutex
			wg sync.WaitGroup
		)
		initTimeout := opts.Timeout
		if initTimeout <= 0 || initTimeout > 3*time.Second {
			initTimeout = 3 * time.Second
		}
		for _, svc := range autoSvcs {
			wg.Add(1)
			go func(target spec.AiService) {
				defer wg.Done()
				pOpts := opts.ProbeOptions
				pOpts.Timeout = initTimeout
				r := ProbeOne(ctx, s, target, pOpts)
				mu.Lock()
				initialProbes[target.ID] = r
				mu.Unlock()
			}(svc)
		}
		wg.Wait()
	}

	allInitialNetErr := len(autoSvcs) > 0
	for _, svc := range autoSvcs {
		if !initialProbes[svc.ID].NetworkError {
			allInitialNetErr = false
			break
		}
	}

	abortedByDeadTunnel := false
	var foundCleanNodes []string
	pickedParts := make([]string, 0)
	failedParts := make([]string, 0)

	for idx, svc := range autoSvcs {
		probe := initialProbes[svc.ID]
		if probe.OK && strings.Contains(probe.Detail, "OK") {
			items = append(items, AutoPickItem{
				Service: svc.ID,
				Label:   svc.Label,
				Status:  "ok",
				Node:    nil,
				Detail:  probe.Detail,
			})
			continue
		}
		if time.Now().After(deadline) {
			failedParts = append(failedParts, svc.Label)
			items = append(items, AutoPickItem{
				Service: svc.ID,
				Label:   svc.Label,
				Status:  "failed",
				Node:    nil,
				Detail:  "лимит времени автоподбора",
			})
			continue
		}

		remSec := int(time.Until(deadline).Seconds())
		if remSec < 1 {
			remSec = 1
		}
		subOpts := opts
		subOpts.BudgetSec = remSec
		if subOpts.MaxCandidates <= 0 {
			subOpts.MaxCandidates = 8
		}
		subOpts.PreferFirstTags = append(append([]string{}, opts.PreferFirstTags...), foundCleanNodes...)

		pickRes, pickErr := PickCleanNode(ctx, s, svc.ID, subOpts)
		if pickErr != nil {
			failedParts = append(failedParts, svc.Label)
			items = append(items, AutoPickItem{
				Service: svc.ID,
				Label:   svc.Label,
				Status:  "failed",
				Node:    nil,
				Detail:  pickErr.Error(),
			})
			continue
		}
		if pickRes.Found && pickRes.SelectedTag != nil {
			sel := *pickRes.SelectedTag
			exists := false
			for _, f := range foundCleanNodes {
				if f == sel {
					exists = true
					break
				}
			}
			if !exists {
				foundCleanNodes = append(foundCleanNodes, sel)
			}
			pickedParts = append(pickedParts, fmt.Sprintf("%s -> %s", svc.Label, sel))
			items = append(items, AutoPickItem{
				Service: svc.ID,
				Label:   svc.Label,
				Status:  "picked",
				Node:    &sel,
				Detail:  pickRes.Detail,
			})
		} else {
			failedParts = append(failedParts, svc.Label)
			items = append(items, AutoPickItem{
				Service: svc.ID,
				Label:   svc.Label,
				Status:  "failed",
				Node:    nil,
				Detail:  pickRes.Detail,
			})
			if strings.Contains(pickRes.Detail, "таймаута подряд") && allInitialNetErr && len(foundCleanNodes) == 0 {
				abortedByDeadTunnel = true
				for _, rem := range autoSvcs[idx+1:] {
					rp := initialProbes[rem.ID]
					if rp.OK && strings.Contains(rp.Detail, "OK") {
						items = append(items, AutoPickItem{
							Service: rem.ID,
							Label:   rem.Label,
							Status:  "ok",
							Node:    nil,
							Detail:  rp.Detail,
						})
					} else {
						failedParts = append(failedParts, rem.Label)
						items = append(items, AutoPickItem{
							Service: rem.ID,
							Label:   rem.Label,
							Status:  "failed",
							Node:    nil,
							Detail:  "нет ответа через туннель",
						})
					}
				}
				break
			}
		}
	}

	var summary string
	switch {
	case abortedByDeadTunnel:
		summary = "Автоподбор ИИ остановлен: нет ответа через туннель (проверьте сеть, подписку или правила фаервола)."
	case len(pickedParts) == 0 && len(failedParts) == 0:
		summary = fmt.Sprintf("Автопроверка ИИ: все %d сервисов работают на текущих узлах.", len(allSvcs))
	case len(pickedParts) > 0 && len(failedParts) == 0:
		summary = "Подобраны чистые ИИ-узлы: " + strings.Join(pickedParts, ", ") + "."
	case len(pickedParts) > 0:
		summary = fmt.Sprintf("Подобраны ИИ-узлы: %s; не найдено чистых узлов для: %s.", strings.Join(pickedParts, ", "), strings.Join(failedParts, ", "))
	default:
		summary = "Не удалось подобрать чистый узел для: " + strings.Join(failedParts, ", ") + "."
	}

	return &AutoPickAllResult{
		Items:   items,
		Summary: summary,
		Picked:  pickedParts,
		Failed:  failedParts,
		Aborted: abortedByDeadTunnel,
	}, nil
}
