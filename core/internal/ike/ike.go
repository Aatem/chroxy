package ike

import (
	"bytes"
	"context"
	"crypto/rand"
	"encoding/binary"
	"fmt"
	"math"
	"net"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"

	"chroxy-core/internal/spec"
)

// WorkProbeEntry holds probe status for a single candidate gateway.
type WorkProbeEntry struct {
	Host  string `json:"host"`
	IP    string `json:"ip"`
	Alive bool   `json:"alive"`
	RttMs int    `json:"rtt_ms"`
}

// WorkPickResult is the JSON output of `chroxy-core pick-work`.
type WorkPickResult struct {
	BestHost    *string          `json:"best_host"`
	BestRttMs   int              `json:"best_rtt_ms"`
	RankedHosts []string         `json:"ranked_hosts"`
	AliveCount  int              `json:"alive_count"`
	TotalCount  int              `json:"total_count"`
	Results     []WorkProbeEntry `json:"results"`
}

// PickOptions configures work VPN IKEv2 probing.
type PickOptions struct {
	Hosts        []string
	ExcludeHosts []string
	Timeout      time.Duration
	Port         int
	// ResolveFn overrides DNS resolution (useful for deterministic tests).
	ResolveFn func(ctx context.Context, hosts []string, timeout time.Duration) map[string][]string
}

// NewIkeSaInitPacket constructs a minimal RFC 7296 IKEv2 IKE_SA_INIT packet with
// random 8-byte initiator SPI and 32-byte nonce.
func NewIkeSaInitPacket() ([]byte, []byte, error) {
	spi := make([]byte, 8)
	if _, err := rand.Read(spi); err != nil {
		return nil, nil, fmt.Errorf("rand spi: %w", err)
	}
	nonce := make([]byte, 32)
	if _, err := rand.Read(nonce); err != nil {
		return nil, nil, fmt.Errorf("rand nonce: %w", err)
	}

	buildTransform := func(isLast bool, tType byte, id uint16, attr []byte) []byte {
		var next byte = 3
		if isLast {
			next = 0
		}
		tLenInt := 8 + len(attr)
		if tLenInt < 0 || tLenInt > math.MaxUint16 {
			panic("ike transform length out of range")
		}
		tLen := uint16(tLenInt)
		out := make([]byte, tLen)
		out[0] = next
		binary.BigEndian.PutUint16(out[2:4], tLen)
		out[4] = tType
		binary.BigEndian.PutUint16(out[6:8], id)
		copy(out[8:], attr)
		return out
	}

	t1 := buildTransform(false, 1, 12, []byte{0x80, 0x0E, 0x01, 0x00}) // ENCR_AES_CBC 256
	t2 := buildTransform(false, 2, 5, nil)                             // PRF_HMAC_SHA2_256
	t3 := buildTransform(false, 3, 12, nil)                            // AUTH_HMAC_SHA2_256_128
	t4 := buildTransform(true, 4, 14, nil)                             // DH Group 14 (2048-bit MODP)

	propLenInt := 8 + len(t1) + len(t2) + len(t3) + len(t4)
	if propLenInt < 0 || propLenInt > math.MaxUint16 {
		return nil, nil, fmt.Errorf("ike proposal length out of range: %d", propLenInt)
	}
	propLen := uint16(propLenInt)
	prop := make([]byte, 8, propLen)
	binary.BigEndian.PutUint16(prop[2:4], propLen)
	prop[4], prop[5], prop[6], prop[7] = 1, 1, 0, 4
	prop = append(prop, t1...)
	prop = append(prop, t2...)
	prop = append(prop, t3...)
	prop = append(prop, t4...)

	saLenInt := 4 + len(prop)
	if saLenInt < 0 || saLenInt > math.MaxUint16 {
		return nil, nil, fmt.Errorf("ike sa length out of range: %d", saLenInt)
	}
	saLen := uint16(saLenInt)
	sa := make([]byte, 4, saLen)
	sa[0] = 34 // Next: KE (34)
	binary.BigEndian.PutUint16(sa[2:4], saLen)
	sa = append(sa, prop...)

	keLen := uint16(4 + 4 + 256)
	ke := make([]byte, keLen)
	ke[0] = 40 // Next: Ni (40)
	binary.BigEndian.PutUint16(ke[2:4], keLen)
	ke[5] = 14 // DH Group 14
	for i := 8; i < len(ke); i++ {
		ke[i] = 0x42
	}

	niLenInt := 4 + len(nonce)
	if niLenInt < 0 || niLenInt > math.MaxUint16 {
		return nil, nil, fmt.Errorf("ike nonce length out of range: %d", niLenInt)
	}
	niLen := uint16(niLenInt)
	ni := make([]byte, 4, niLen)
	binary.BigEndian.PutUint16(ni[2:4], niLen)
	ni = append(ni, nonce...)

	totalLenInt := 28 + len(sa) + len(ke) + len(ni)
	if totalLenInt < 0 || totalLenInt > math.MaxUint32 {
		return nil, nil, fmt.Errorf("ike packet length out of range: %d", totalLenInt)
	}
	totalLen := uint32(totalLenInt)
	pkt := make([]byte, 28, totalLen)
	copy(pkt[0:8], spi)
	pkt[16] = 33   // Next payload: SA (33)
	pkt[17] = 0x20 // IKEv2 (2.0)
	pkt[18] = 34   // Exchange type: IKE_SA_INIT (34)
	pkt[19] = 0x08 // Flags: Initiator
	binary.BigEndian.PutUint32(pkt[24:28], totalLen)
	pkt = append(pkt, sa...)
	pkt = append(pkt, ke...)
	pkt = append(pkt, ni...)
	return pkt, spi, nil
}

// ResolveHostListIPv4 resolves IPv4 addresses for all unique hosts in parallel,
// excluding sing-box FakeIP (198.19.0.0/16) addresses.
func ResolveHostListIPv4(ctx context.Context, hosts []string, timeout time.Duration) map[string][]string {
	if timeout <= 0 {
		timeout = 1500 * time.Millisecond
	}
	unique := make([]string, 0, len(hosts))
	seen := make(map[string]struct{}, len(hosts))
	out := make(map[string][]string, len(hosts))

	for _, raw := range hosts {
		h := spec.NormalizeHost(raw)
		if h == "" {
			continue
		}
		if _, ok := seen[h]; ok {
			continue
		}
		seen[h] = struct{}{}
		unique = append(unique, h)
		out[h] = []string{}
	}
	if len(unique) == 0 {
		return out
	}

	resolveCtx, cancel := context.WithTimeout(ctx, timeout)
	defer cancel()

	var (
		mu sync.Mutex
		wg sync.WaitGroup
	)
	resolver := net.DefaultResolver

	for _, h := range unique {
		if spec.IsValidIPv4(h) {
			if !strings.HasPrefix(h, "198.19.") {
				out[h] = []string{h}
			}
			continue
		}
		wg.Add(1)
		go func(host string) {
			defer wg.Done()
			ips, err := resolver.LookupIP(resolveCtx, "ip4", host)
			if err != nil {
				return
			}
			ipSeen := make(map[string]struct{}, len(ips))
			list := make([]string, 0, len(ips))
			for _, ip := range ips {
				v4 := ip.To4()
				if v4 == nil {
					continue
				}
				s := v4.String()
				if strings.HasPrefix(s, "198.19.") {
					continue
				}
				if _, ok := ipSeen[s]; ok {
					continue
				}
				ipSeen[s] = struct{}{}
				list = append(list, s)
			}
			sort.Strings(list)
			mu.Lock()
			out[host] = list
			mu.Unlock()
		}(h)
	}
	wg.Wait()
	return out
}

type probeStatus struct {
	alive bool
	rttMs int
}

// ProbeSingleUDP sends an IKEv2 IKE_SA_INIT packet to ip:port and measures RTT.
func ProbeSingleUDP(ctx context.Context, ip string, port int, timeout time.Duration) (bool, int) {
	if port <= 0 {
		port = 500
	}
	if timeout <= 0 {
		timeout = 1500 * time.Millisecond
	}
	pkt, spi, err := NewIkeSaInitPacket()
	if err != nil {
		return false, -1
	}

	addr := net.JoinHostPort(ip, strconv.Itoa(port))
	d := net.Dialer{Timeout: timeout}
	conn, err := d.DialContext(ctx, "udp4", addr)
	if err != nil {
		return false, -1
	}
	defer func() { _ = conn.Close() }()

	deadline := time.Now().Add(timeout)
	if ctxDL, ok := ctx.Deadline(); ok && ctxDL.Before(deadline) {
		deadline = ctxDL
	}
	_ = conn.SetDeadline(deadline)

	t0 := time.Now()
	n, err := conn.Write(pkt)
	if err != nil || n != len(pkt) {
		return false, -1
	}

	buf := make([]byte, 4096)
	rn, err := conn.Read(buf)
	if err != nil {
		return false, -1
	}
	dtMs := int(time.Since(t0).Milliseconds())
	if dtMs < 1 {
		dtMs = 1
	}
	if rn < 28 || buf[17] != 0x20 || buf[18] != 34 || !bytes.Equal(buf[0:8], spi) {
		return false, -1
	}
	return true, dtMs
}

// PickWork resolves all candidate hosts in parallel, deduplicates by IPv4,
// probes UDP:500 IKEv2 SA_INIT in parallel, and returns ranked results with
// tie-breaking in favor of spec.WorkVpnHostDefault.
func PickWork(ctx context.Context, s *spec.Spec, opts PickOptions) *WorkPickResult {
	rawCandidates := opts.Hosts
	if len(rawCandidates) == 0 && s != nil {
		rawCandidates = s.WorkVpnPool
	}
	timeout := opts.Timeout
	if timeout <= 0 {
		timeout = 1500 * time.Millisecond
	}
	port := opts.Port
	if port <= 0 {
		port = 500
	}
	defaultHost := ""
	if s != nil {
		defaultHost = spec.NormalizeHost(s.WorkVpnHostDefault)
	}

	normCandidates := make([]string, 0, len(rawCandidates))
	for _, raw := range rawCandidates {
		if h := spec.NormalizeHost(raw); h != "" {
			normCandidates = append(normCandidates, h)
		}
	}

	resolveFn := opts.ResolveFn
	if resolveFn == nil {
		resolveFn = ResolveHostListIPv4
	}
	dnsMap := resolveFn(ctx, normCandidates, timeout)

	ipOrder := make([]string, 0, len(normCandidates))
	ipSeen := make(map[string]struct{}, len(normCandidates))
	candFirstIP := make(map[string]string, len(normCandidates))

	for _, h := range normCandidates {
		ips := dnsMap[h]
		if len(ips) > 0 && ips[0] != "" {
			ip0 := ips[0]
			candFirstIP[h] = ip0
			if _, ok := ipSeen[ip0]; !ok {
				ipSeen[ip0] = struct{}{}
				ipOrder = append(ipOrder, ip0)
			}
		} else {
			candFirstIP[h] = ""
		}
	}

	probeByIP := make(map[string]probeStatus, len(ipOrder))
	for _, ip := range ipOrder {
		probeByIP[ip] = probeStatus{alive: false, rttMs: -1}
	}

	if len(ipOrder) > 0 {
		var (
			mu sync.Mutex
			wg sync.WaitGroup
		)
		for _, ip := range ipOrder {
			wg.Add(1)
			go func(targetIP string) {
				defer wg.Done()
				alive, rtt := ProbeSingleUDP(ctx, targetIP, port, timeout)
				mu.Lock()
				probeByIP[targetIP] = probeStatus{alive: alive, rttMs: rtt}
				mu.Unlock()
			}(ip)
		}
		wg.Wait()
	}

	entries := make([]WorkProbeEntry, 0, len(normCandidates))
	for _, h := range normCandidates {
		ip0 := candFirstIP[h]
		if ip0 == "" {
			entries = append(entries, WorkProbeEntry{Host: h, IP: "", Alive: false, RttMs: -1})
		} else {
			pr := probeByIP[ip0]
			entries = append(entries, WorkProbeEntry{Host: h, IP: ip0, Alive: pr.alive, RttMs: pr.rttMs})
		}
	}

	exclSet := make(map[string]struct{}, len(opts.ExcludeHosts))
	for _, eh := range opts.ExcludeHosts {
		if nh := spec.NormalizeHost(eh); nh != "" {
			exclSet[nh] = struct{}{}
		}
	}

	type aliveCand struct {
		host     string
		rtt      int
		index    int
		excluded bool
	}
	aliveCands := make([]aliveCand, 0, len(normCandidates))
	for idx, h := range normCandidates {
		ip0 := candFirstIP[h]
		if ip0 == "" {
			continue
		}
		pr := probeByIP[ip0]
		if !pr.alive {
			continue
		}
		_, isExcl := exclSet[h]
		aliveCands = append(aliveCands, aliveCand{
			host:     h,
			rtt:      pr.rttMs,
			index:    idx,
			excluded: isExcl,
		})
	}

	sort.Slice(aliveCands, func(i, j int) bool {
		a, b := aliveCands[i], aliveCands[j]
		if a.excluded != b.excluded {
			return !a.excluded
		}
		if a.rtt != b.rtt {
			return a.rtt < b.rtt
		}
		aDef := defaultHost != "" && a.host == defaultHost
		bDef := defaultHost != "" && b.host == defaultHost
		if aDef != bDef {
			return aDef
		}
		return a.index < b.index
	})

	rankedHosts := make([]string, 0, len(aliveCands))
	for _, c := range aliveCands {
		rankedHosts = append(rankedHosts, c.host)
	}

	var bestHost *string
	bestRtt := -1
	if len(aliveCands) > 0 {
		h := aliveCands[0].host
		bestHost = &h
		bestRtt = aliveCands[0].rtt
	}

	return &WorkPickResult{
		BestHost:    bestHost,
		BestRttMs:   bestRtt,
		RankedHosts: rankedHosts,
		AliveCount:  len(aliveCands),
		TotalCount:  len(normCandidates),
		Results:     entries,
	}
}
