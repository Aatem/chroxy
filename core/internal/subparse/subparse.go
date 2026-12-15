package subparse

import (
	"encoding/base64"
	"encoding/json"
	"fmt"
	"math"
	"net/url"
	"regexp"
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"

	"chroxy-core/internal/spec"
	"gopkg.in/yaml.v3"
)

// Outbound is a sing-box 1.14 outbound JSON object.
type Outbound map[string]any

// Stats captures parsing and filtering metrics.
type Stats struct {
	TotalInput      int `json:"total_input"`
	Parsed          int `json:"parsed"`
	Filtered        int `json:"filtered"`
	ExcludedByRegex int `json:"excluded_by_regex"`
	Skipped         int `json:"skipped"`
	Duplicates      int `json:"duplicates"`
}

// ParseOptions customizes subscription parsing and filtering.
type ParseOptions struct {
	IncludeRegex     string
	ExcludeRegex     string
	UseDefaultFilter bool // When true and ExcludeRegex is empty, apply spec.DefaultExcludeNodeRegex.
}

// Result is the canonical output of parse-sub.
type Result struct {
	Format            string     `json:"format"`
	Outbounds         []Outbound `json:"outbounds"`
	FilteredOutbounds []Outbound `json:"filtered_outbounds"`
	Tags              []string   `json:"tags"`
	FilteredTags      []string   `json:"filtered_tags"`
	Warnings          []string   `json:"warnings"`
	Stats             Stats      `json:"stats"`
}

var (
	reURIProto     = regexp.MustCompile(`(?i)^(vless|ss|trojan|vmess|hysteria2|hy2)://`)
	reProxiesKey   = regexp.MustCompile(`(?m)^\s*proxies\s*:`)
	stubHostLookup = map[string]struct{}{
		"1.1.1.1":     {},
		"0.0.0.0":     {},
		"127.0.0.1":   {},
		"::1":         {},
		"localhost":   {},
		"example.com": {},
	}
)

// IsStubHost returns true for placeholder/loopback hosts used in info banners.
func IsStubHost(host string) bool {
	h := strings.ToLower(strings.TrimSpace(host))
	if h == "" {
		return true
	}
	_, ok := stubHostLookup[h]
	return ok
}

// DecodeBase64Flexible decodes standard or URL-safe base64 with or without padding/whitespace.
func DecodeBase64Flexible(raw string) ([]byte, bool) {
	s := strings.TrimSpace(raw)
	if s == "" {
		return nil, false
	}
	var b strings.Builder
	b.Grow(len(s))
	for _, r := range s {
		if unicode.IsSpace(r) {
			continue
		}
		switch r {
		case '-':
			b.WriteByte('+')
		case '_':
			b.WriteByte('/')
		default:
			b.WriteRune(r)
		}
	}
	cleaned := b.String()
	if cleaned == "" {
		return nil, false
	}
	if mod := len(cleaned) % 4; mod != 0 {
		cleaned += strings.Repeat("=", 4-mod)
	}
	data, err := base64.StdEncoding.DecodeString(cleaned)
	if err != nil {
		return nil, false
	}
	return data, true
}

// percentDecodeNoPlus decodes %XX percent-encoding WITHOUT turning '+' into space.
// If an invalid % escape is encountered, valid %XX sequences are still decoded safely.
func percentDecodeNoPlus(s string) string {
	if !strings.ContainsRune(s, '%') {
		return s
	}
	if dec, err := url.PathUnescape(s); err == nil {
		return dec
	}
	var out strings.Builder
	out.Grow(len(s))
	for i := 0; i < len(s); i++ {
		if s[i] == '%' && i+2 < len(s) {
			if hi, ok1 := unhex(s[i+1]); ok1 {
				if lo, ok2 := unhex(s[i+2]); ok2 {
					out.WriteByte(hi<<4 | lo)
					i += 2
					continue
				}
			}
		}
		out.WriteByte(s[i])
	}
	return out.String()
}

func unhex(c byte) (byte, bool) {
	switch {
	case '0' <= c && c <= '9':
		return c - '0', true
	case 'a' <= c && c <= 'f':
		return c - 'a' + 10, true
	case 'A' <= c && c <= 'F':
		return c - 'A' + 10, true
	default:
		return 0, false
	}
}

// ParseQueryMap parses URL query parameters preserving literal '+' characters.
func ParseQueryMap(rawQuery string) map[string]string {
	m := make(map[string]string)
	q := strings.TrimPrefix(strings.TrimSpace(rawQuery), "?")
	if q == "" {
		return m
	}
	for _, pair := range strings.Split(q, "&") {
		if pair == "" {
			continue
		}
		var rawK, rawV string
		if idx := strings.IndexByte(pair, '='); idx >= 0 {
			rawK = pair[:idx]
			rawV = pair[idx+1:]
		} else {
			rawK = pair
		}
		k := strings.ToLower(strings.TrimSpace(percentDecodeNoPlus(rawK)))
		v := percentDecodeNoPlus(rawV)
		if k != "" {
			m[k] = v
		}
	}
	return m
}

// SanitizeTag removes ASCII/Unicode control characters while preserving emojis and UTF-8 text.
func SanitizeTag(raw string) string {
	var b strings.Builder
	b.Grow(len(raw))
	for _, r := range raw {
		if r == '\r' || r == '\n' || r == '\t' {
			b.WriteByte(' ')
			continue
		}
		if unicode.IsControl(r) {
			continue
		}
		b.WriteRune(r)
	}
	// Collapse repeated ASCII spaces without disturbing non-space runes.
	fields := strings.Fields(b.String())
	return strings.Join(fields, " ")
}

func isTruthy(v string) bool {
	switch strings.ToLower(strings.TrimSpace(v)) {
	case "1", "true", "yes":
		return true
	default:
		return false
	}
}

func splitCSV(raw string) []string {
	if strings.TrimSpace(raw) == "" {
		return nil
	}
	var out []string
	for _, part := range strings.Split(raw, ",") {
		p := strings.TrimSpace(part)
		if p != "" {
			out = append(out, p)
		}
	}
	return out
}

func firstNonEmpty(vals ...string) string {
	for _, v := range vals {
		t := strings.TrimSpace(v)
		if t != "" {
			return t
		}
	}
	return ""
}

// parseHostPort splits host[:port] with support for IPv6 brackets and a default port when omitted.
// Returns an error if a port delimiter is present with an invalid port value.
func parseHostPort(raw string, defaultPort int) (string, int, error) {
	s := strings.TrimSpace(raw)
	if s == "" {
		return "", 0, fmt.Errorf("пустой хост")
	}
	if strings.HasPrefix(s, "[") {
		end := strings.IndexByte(s, ']')
		if end < 0 {
			return "", 0, fmt.Errorf("незакрытая скобка IPv6: %s", s)
		}
		host := strings.TrimSpace(s[1:end])
		rest := s[end+1:]
		if rest == "" {
			return host, defaultPort, nil
		}
		if !strings.HasPrefix(rest, ":") {
			return "", 0, fmt.Errorf("некорректный порт после IPv6: %s", s)
		}
		portStr := strings.TrimSpace(rest[1:])
		p, err := parseStrictPort(portStr)
		if err != nil {
			return "", 0, err
		}
		return host, p, nil
	}
	colonCount := strings.Count(s, ":")
	if colonCount == 0 {
		return s, defaultPort, nil
	}
	if colonCount == 1 {
		idx := strings.IndexByte(s, ':')
		host := strings.TrimSpace(s[:idx])
		portStr := strings.TrimSpace(s[idx+1:])
		p, err := parseStrictPort(portStr)
		if err != nil {
			return "", 0, err
		}
		return host, p, nil
	}
	// Bare IPv6 without brackets and without port
	return s, defaultPort, nil
}

func parseStrictPort(portStr string) (int, error) {
	if portStr == "" {
		return 0, fmt.Errorf("пустой порт")
	}
	p, err := strconv.Atoi(portStr)
	if err != nil || p < 1 || p > 65535 {
		return 0, fmt.Errorf("невалидный порт %q", portStr)
	}
	return p, nil
}

type splitURI struct {
	scheme   string
	userInfo string
	hostPort string
	rawQuery string
	tag      string
}

func splitRawProxyURI(line string) (*splitURI, error) {
	cleaned := strings.TrimSpace(line)
	if cleaned == "" {
		return nil, fmt.Errorf("пустая строка")
	}
	basePart := cleaned
	tag := ""
	if idx := strings.IndexByte(cleaned, '#'); idx >= 0 {
		basePart = cleaned[:idx]
		tag = SanitizeTag(percentDecodeNoPlus(cleaned[idx+1:]))
	}
	sep := strings.Index(basePart, "://")
	if sep <= 0 {
		return nil, fmt.Errorf("отсутствует схема URI")
	}
	scheme := strings.ToLower(strings.TrimSpace(basePart[:sep]))
	rest := basePart[sep+3:]

	rawQuery := ""
	if qIdx := strings.IndexByte(rest, '?'); qIdx >= 0 {
		rawQuery = rest[qIdx+1:]
		rest = rest[:qIdx]
	}
	authority := rest
	if slIdx := strings.IndexByte(rest, '/'); slIdx >= 0 {
		authority = rest[:slIdx]
	}
	userInfo := ""
	hostPort := authority
	if atIdx := strings.LastIndexByte(authority, '@'); atIdx >= 0 {
		userInfo = authority[:atIdx]
		hostPort = authority[atIdx+1:]
	}
	return &splitURI{
		scheme:   scheme,
		userInfo: userInfo,
		hostPort: hostPort,
		rawQuery: rawQuery,
		tag:      tag,
	}, nil
}

func buildTransport(netType, pathVal, hostHeader, serviceName string, hostList []string) (map[string]any, error) {
	nt := strings.ToLower(strings.TrimSpace(netType))
	switch nt {
	case "", "tcp", "raw", "none":
		return nil, nil
	case "ws":
		p := strings.TrimSpace(pathVal)
		if p == "" {
			p = "/"
		}
		tr := map[string]any{
			"type": "ws",
			"path": p,
		}
		if h := strings.TrimSpace(hostHeader); h != "" {
			tr["headers"] = map[string]any{"Host": h}
		}
		return tr, nil
	case "grpc":
		svc := firstNonEmpty(serviceName, pathVal)
		return map[string]any{
			"type":         "grpc",
			"service_name": svc,
		}, nil
	case "httpupgrade":
		p := strings.TrimSpace(pathVal)
		if p == "" {
			p = "/"
		}
		tr := map[string]any{
			"type": "httpupgrade",
			"path": p,
		}
		if h := strings.TrimSpace(hostHeader); h != "" {
			tr["host"] = h
		}
		return tr, nil
	case "http", "h2":
		p := strings.TrimSpace(pathVal)
		if p == "" {
			p = "/"
		}
		tr := map[string]any{
			"type": "http",
			"path": p,
		}
		hosts := hostList
		if len(hosts) == 0 && strings.TrimSpace(hostHeader) != "" {
			hosts = splitCSV(hostHeader)
		}
		if len(hosts) > 0 {
			tr["host"] = hosts
		}
		return tr, nil
	default:
		return nil, fmt.Errorf("неподдерживаемый транспорт %q", netType)
	}
}

func buildTLSFromParams(params map[string]string, server string, forceTLS bool, useHostFallback bool) (map[string]any, error) {
	sec := strings.ToLower(strings.TrimSpace(params["security"]))
	useTLS := forceTLS || sec == "tls" || sec == "reality"
	if !useTLS {
		return nil, nil
	}
	var sni string
	if useHostFallback {
		sni = firstNonEmpty(params["sni"], params["peer"], params["host"], server)
	} else {
		sni = firstNonEmpty(params["sni"], params["peer"], server)
	}
	tlsObj := map[string]any{
		"enabled": true,
	}
	if sni != "" {
		tlsObj["server_name"] = sni
	}
	if alpn := splitCSV(params["alpn"]); len(alpn) > 0 {
		tlsObj["alpn"] = alpn
	}
	if isTruthy(params["allowinsecure"]) || isTruthy(params["insecure"]) {
		tlsObj["insecure"] = true
	}
	fp := strings.TrimSpace(params["fp"])
	if fp != "" {
		tlsObj["utls"] = map[string]any{
			"enabled":     true,
			"fingerprint": fp,
		}
	}
	if sec == "reality" {
		pbk := strings.TrimSpace(params["pbk"])
		if pbk == "" {
			return nil, fmt.Errorf("отсутствует параметр pbk для REALITY")
		}
		reality := map[string]any{
			"enabled":    true,
			"public_key": pbk,
		}
		if sid := strings.TrimSpace(params["sid"]); sid != "" {
			reality["short_id"] = sid
		}
		tlsObj["reality"] = reality
		if fp == "" {
			tlsObj["utls"] = map[string]any{
				"enabled":     true,
				"fingerprint": "chrome",
			}
		}
	}
	return tlsObj, nil
}

// ParseSingleURI parses a single proxy URI into a sing-box outbound.
func ParseSingleURI(uriLine string) (Outbound, error) {
	cleaned := strings.TrimSpace(uriLine)
	if cleaned == "" {
		return nil, fmt.Errorf("пустая строка")
	}
	low := strings.ToLower(cleaned)
	switch {
	case strings.HasPrefix(low, "vmess://"):
		return parseVmessURI(cleaned)
	case strings.HasPrefix(low, "ss://"):
		return parseSSURI(cleaned)
	}

	u, err := splitRawProxyURI(cleaned)
	if err != nil {
		return nil, err
	}
	server, port, err := parseHostPort(u.hostPort, 443)
	if err != nil {
		return nil, fmt.Errorf("%s: %w", u.scheme, err)
	}
	if IsStubHost(server) {
		return nil, fmt.Errorf("пропущен служебный хост %q", server)
	}
	params := ParseQueryMap(u.rawQuery)
	tag := u.tag
	if tag == "" {
		tag = fmt.Sprintf("%s:%d", server, port)
	}

	switch u.scheme {
	case "vless":
		uuid := strings.TrimSpace(percentDecodeNoPlus(u.userInfo))
		if uuid == "" {
			return nil, fmt.Errorf("vless: пустой UUID")
		}
		ob := Outbound{
			"type":        "vless",
			"tag":         tag,
			"server":      server,
			"server_port": port,
			"uuid":        uuid,
		}
		if flow := strings.TrimSpace(params["flow"]); flow != "" {
			ob["flow"] = flow
		}
		tlsObj, err := buildTLSFromParams(params, server, false, true)
		if err != nil {
			return nil, fmt.Errorf("vless (%s): %w", tag, err)
		}
		if tlsObj != nil {
			ob["tls"] = tlsObj
		}
		netType := firstNonEmpty(params["type"], "tcp")
		svcName := firstNonEmpty(params["servicename"], params["service_name"])
		tr, err := buildTransport(netType, params["path"], params["host"], svcName, nil)
		if err != nil {
			return nil, fmt.Errorf("vless (%s): %w", tag, err)
		}
		if tr != nil {
			ob["transport"] = tr
		}
		return ob, nil

	case "trojan":
		pass := percentDecodeNoPlus(u.userInfo)
		if strings.TrimSpace(pass) == "" {
			return nil, fmt.Errorf("trojan: пустой пароль")
		}
		ob := Outbound{
			"type":        "trojan",
			"tag":         tag,
			"server":      server,
			"server_port": port,
			"password":    pass,
		}
		tlsObj, err := buildTLSFromParams(params, server, true, true)
		if err != nil {
			return nil, fmt.Errorf("trojan (%s): %w", tag, err)
		}
		if tlsObj != nil {
			ob["tls"] = tlsObj
		}
		netType := firstNonEmpty(params["type"], "tcp")
		svcName := firstNonEmpty(params["servicename"], params["service_name"])
		tr, err := buildTransport(netType, params["path"], params["host"], svcName, nil)
		if err != nil {
			return nil, fmt.Errorf("trojan (%s): %w", tag, err)
		}
		if tr != nil {
			ob["transport"] = tr
		}
		return ob, nil

	case "hysteria2", "hy2":
		pass := percentDecodeNoPlus(u.userInfo)
		if strings.TrimSpace(pass) == "" {
			return nil, fmt.Errorf("hysteria2: пустой пароль")
		}
		ob := Outbound{
			"type":        "hysteria2",
			"tag":         tag,
			"server":      server,
			"server_port": port,
			"password":    pass,
		}
		tlsObj, err := buildTLSFromParams(params, server, true, false)
		if err != nil {
			return nil, fmt.Errorf("hysteria2 (%s): %w", tag, err)
		}
		if tlsObj != nil {
			ob["tls"] = tlsObj
		}
		if strings.EqualFold(strings.TrimSpace(params["obfs"]), "salamander") {
			if obfsPwd := params["obfs-password"]; strings.TrimSpace(obfsPwd) != "" {
				ob["obfs"] = map[string]any{
					"type":     "salamander",
					"password": obfsPwd,
				}
			}
		}
		return ob, nil

	default:
		return nil, fmt.Errorf("неподдерживаемый протокол %q", u.scheme)
	}
}

func parseVmessURI(line string) (Outbound, error) {
	body := strings.TrimSpace(line[len("vmess://"):])
	fragTag := ""
	if idx := strings.IndexByte(body, '#'); idx >= 0 {
		fragTag = SanitizeTag(percentDecodeNoPlus(body[idx+1:]))
		body = strings.TrimSpace(body[:idx])
	}
	rawJSON, ok := DecodeBase64Flexible(body)
	if !ok {
		return nil, fmt.Errorf("vmess: некорректный base64")
	}
	var obj map[string]any
	if err := json.Unmarshal(rawJSON, &obj); err != nil {
		return nil, fmt.Errorf("vmess: некорректный JSON: %w", err)
	}
	server := strings.TrimSpace(anyToString(obj["add"]))
	if IsStubHost(server) {
		return nil, fmt.Errorf("vmess: пропущен служебный хост %q", server)
	}
	uuid := strings.TrimSpace(anyToString(obj["id"]))
	if uuid == "" {
		return nil, fmt.Errorf("vmess: пустой UUID")
	}

	port := 443
	if rawPort, exists := obj["port"]; exists && rawPort != nil {
		ps := strings.TrimSpace(anyToString(rawPort))
		if ps != "" {
			p, err := parseStrictPort(ps)
			if err != nil {
				return nil, fmt.Errorf("vmess: %w", err)
			}
			port = p
		}
	}

	aid := 0
	if rawAid, exists := obj["aid"]; exists && rawAid != nil {
		if n, ok := anyToInt(rawAid); ok && n >= 0 {
			aid = n
		}
	}

	ps := SanitizeTag(anyToString(obj["ps"]))
	tag := firstNonEmpty(ps, fragTag, fmt.Sprintf("%s:%d", server, port))
	scy := firstNonEmpty(anyToString(obj["scy"]), anyToString(obj["security"]), "auto")

	ob := Outbound{
		"type":        "vmess",
		"tag":         tag,
		"server":      server,
		"server_port": port,
		"uuid":        uuid,
		"security":    scy,
		"alter_id":    aid,
	}

	tlsStr := strings.ToLower(strings.TrimSpace(anyToString(obj["tls"])))
	if tlsStr == "tls" || tlsStr == "true" || tlsStr == "1" {
		sni := firstNonEmpty(anyToString(obj["sni"]), anyToString(obj["host"]), server)
		tlsObj := map[string]any{
			"enabled":     true,
			"server_name": sni,
		}
		if fp := strings.TrimSpace(anyToString(obj["fp"])); fp != "" {
			tlsObj["utls"] = map[string]any{
				"enabled":     true,
				"fingerprint": fp,
			}
		}
		if alpn := anyToStringSlice(obj["alpn"]); len(alpn) > 0 {
			tlsObj["alpn"] = alpn
		}
		if anyToBool(obj["allowInsecure"]) || anyToBool(obj["allowinsecure"]) || anyToBool(obj["insecure"]) || anyToBool(obj["skip-cert-verify"]) {
			tlsObj["insecure"] = true
		}
		ob["tls"] = tlsObj
	}

	netType := firstNonEmpty(anyToString(obj["net"]), "tcp")
	hostVal := anyToString(obj["host"])
	pathVal := anyToString(obj["path"])
	svcName := firstNonEmpty(anyToString(obj["serviceName"]), anyToString(obj["servicename"]), pathVal)
	tr, err := buildTransport(netType, pathVal, hostVal, svcName, nil)
	if err != nil {
		return nil, fmt.Errorf("vmess (%s): %w", tag, err)
	}
	if tr != nil {
		ob["transport"] = tr
	}
	return ob, nil
}

func parseSSURI(line string) (Outbound, error) {
	body := strings.TrimSpace(line[len("ss://"):])
	tag := ""
	if idx := strings.IndexByte(body, '#'); idx >= 0 {
		tag = SanitizeTag(percentDecodeNoPlus(body[idx+1:]))
		body = body[:idx]
	}
	if qIdx := strings.IndexByte(body, '?'); qIdx >= 0 {
		body = body[:qIdx]
	}
	body = strings.TrimSpace(body)
	if body == "" {
		return nil, fmt.Errorf("ss: пустой URI")
	}

	var credPart, hostPort string
	if atIdx := strings.LastIndexByte(body, '@'); atIdx < 0 {
		// Legacy format: ss://base64(method:password@host:port)#tag
		dec, ok := DecodeBase64Flexible(body)
		if !ok {
			return nil, fmt.Errorf("ss: некорректный legacy base64")
		}
		decStr := strings.TrimSpace(string(dec))
		at := strings.LastIndexByte(decStr, '@')
		if at < 0 {
			return nil, fmt.Errorf("ss: отсутствует '@' в legacy URI")
		}
		credPart = decStr[:at]
		hostPort = decStr[at+1:]
	} else {
		// SIP002 format: ss://base64(method:password)@host:port#tag or ss://method:password@host:port#tag
		userPart := percentDecodeNoPlus(body[:atIdx])
		hostPort = body[atIdx+1:]
		if strings.ContainsRune(userPart, ':') {
			credPart = userPart
		} else {
			dec, ok := DecodeBase64Flexible(userPart)
			if !ok {
				return nil, fmt.Errorf("ss: некорректный base64 в userinfo")
			}
			credPart = string(dec)
		}
	}

	colon := strings.IndexByte(credPart, ':')
	if colon <= 0 {
		return nil, fmt.Errorf("ss: отсутствует method:password")
	}
	method := strings.TrimSpace(credPart[:colon])
	password := credPart[colon+1:]
	if method == "" || password == "" {
		return nil, fmt.Errorf("ss: пустой method или password")
	}

	// Strip trailing slash in hostPort if any (e.g. ss://...@host:8388/#tag)
	if sl := strings.IndexByte(hostPort, '/'); sl >= 0 {
		hostPort = hostPort[:sl]
	}
	server, port, err := parseHostPort(hostPort, 443)
	if err != nil {
		return nil, fmt.Errorf("ss: %w", err)
	}
	if IsStubHost(server) {
		return nil, fmt.Errorf("ss: пропущен служебный хост %q", server)
	}
	if tag == "" {
		tag = fmt.Sprintf("%s:%d", server, port)
	}
	return Outbound{
		"type":        "shadowsocks",
		"tag":         tag,
		"server":      server,
		"server_port": port,
		"method":      method,
		"password":    password,
	}, nil
}

// ParseSubscription parses raw URI lines, base64-encoded subscriptions, or Clash YAML into normalized sing-box outbounds.
func ParseSubscription(s *spec.Spec, rawText string, opts ParseOptions) (*Result, error) {
	cleaned := strings.TrimPrefix(rawText, "\uFEFF")
	cleaned = strings.TrimSpace(cleaned)

	res := &Result{
		Format:            "empty",
		Outbounds:         []Outbound{},
		FilteredOutbounds: []Outbound{},
		Tags:              []string{},
		FilteredTags:      []string{},
		Warnings:          []string{},
	}
	if cleaned == "" {
		return res, nil
	}

	var rawOutbounds []Outbound
	var warnings []string
	totalInput := 0
	skipped := 0

	if lines := extractURILines(cleaned); len(lines) > 0 {
		res.Format = "uri"
		totalInput = len(lines)
		rawOutbounds, skipped, warnings = parseURILines(lines)
	} else if dec, ok := DecodeBase64Flexible(cleaned); ok && utf8.Valid(dec) {
		decStr := strings.TrimSpace(strings.TrimPrefix(string(dec), "\uFEFF"))
		if lines := extractURILines(decStr); len(lines) > 0 {
			res.Format = "base64"
			totalInput = len(lines)
			rawOutbounds, skipped, warnings = parseURILines(lines)
		} else if reProxiesKey.MatchString(decStr) {
			res.Format = "clash_yaml"
			rawOutbounds, totalInput, skipped, warnings = parseClashYAML(decStr)
		}
	}

	if res.Format == "empty" && reProxiesKey.MatchString(cleaned) {
		res.Format = "clash_yaml"
		rawOutbounds, totalInput, skipped, warnings = parseClashYAML(cleaned)
	}

	normalized, dups, normSkipped, normWarnings := normalizeOutbounds(s, rawOutbounds)
	warnings = append(warnings, normWarnings...)
	skipped += normSkipped

	tags := make([]string, 0, len(normalized))
	for _, ob := range normalized {
		if t, ok := ob["tag"].(string); ok {
			tags = append(tags, t)
		}
	}

	excludePattern := opts.ExcludeRegex
	if excludePattern == "" && opts.UseDefaultFilter && s != nil {
		excludePattern = s.DefaultExcludeNodeRegex
	}
	filtered, err := FilterOutbounds(normalized, opts.IncludeRegex, excludePattern)
	if err != nil {
		return nil, err
	}
	filteredTags := make([]string, 0, len(filtered))
	for _, ob := range filtered {
		if t, ok := ob["tag"].(string); ok {
			filteredTags = append(filteredTags, t)
		}
	}

	if warnings == nil {
		warnings = []string{}
	}
	res.Outbounds = normalized
	res.FilteredOutbounds = filtered
	res.Tags = tags
	res.FilteredTags = filteredTags
	res.Warnings = warnings
	res.Stats = Stats{
		TotalInput:      totalInput,
		Parsed:          len(normalized),
		Filtered:        len(filtered),
		ExcludedByRegex: len(normalized) - len(filtered),
		Skipped:         skipped,
		Duplicates:      dups,
	}
	return res, nil
}

func extractURILines(text string) []string {
	var lines []string
	for _, raw := range strings.Split(text, "\n") {
		l := strings.TrimSpace(raw)
		if l == "" {
			continue
		}
		if reURIProto.MatchString(l) {
			lines = append(lines, l)
		}
	}
	return lines
}

func parseURILines(lines []string) ([]Outbound, int, []string) {
	var out []Outbound
	var warnings []string
	skipped := 0
	for i, line := range lines {
		ob, err := ParseSingleURI(line)
		if err != nil {
			skipped++
			warnings = append(warnings, fmt.Sprintf("строка %d: %s", i+1, err.Error()))
			continue
		}
		out = append(out, ob)
	}
	return out, skipped, warnings
}

// normalizeOutbounds deduplicates endpoints, strips control characters from tags,
// and renames collisions with reserved tags or previously used tags as "Tag (2)".
func normalizeOutbounds(s *spec.Spec, rawOutbounds []Outbound) ([]Outbound, int, int, []string) {
	result := make([]Outbound, 0, len(rawOutbounds))
	usedTags := make(map[string]struct{}, len(rawOutbounds)+16)
	if s != nil {
		for _, rt := range s.ReservedOutboundTags {
			usedTags[strings.ToLower(strings.TrimSpace(rt))] = struct{}{}
		}
	}
	seenEndpoints := make(map[string]struct{}, len(rawOutbounds))
	dups := 0
	skipped := 0
	var warnings []string

	for _, ob := range rawOutbounds {
		if ob == nil {
			skipped++
			continue
		}
		obType, _ := ob["type"].(string)
		srv, _ := ob["server"].(string)
		port, _ := anyToInt(ob["server_port"])
		if obType == "" || IsStubHost(srv) || port <= 0 || port > 65535 {
			skipped++
			warnings = append(warnings, fmt.Sprintf("пропущен некорректный узел %q (%s:%d)", anyToString(ob["tag"]), srv, port))
			continue
		}

		authKey := firstNonEmpty(anyToString(ob["uuid"]), anyToString(ob["password"]))
		trType := ""
		trPath := ""
		trSvc := ""
		if tr, ok := ob["transport"].(map[string]any); ok {
			trType = anyToString(tr["type"])
			trPath = anyToString(tr["path"])
			trSvc = anyToString(tr["service_name"])
		}
		epKey := strings.ToLower(fmt.Sprintf("%s|%s|%d|%s|%s|%s|%s", obType, srv, port, authKey, trType, trPath, trSvc))
		if _, exists := seenEndpoints[epKey]; exists {
			dups++
			continue
		}
		seenEndpoints[epKey] = struct{}{}

		baseTag := SanitizeTag(anyToString(ob["tag"]))
		if baseTag == "" {
			baseTag = fmt.Sprintf("%s:%d", srv, port)
		}
		finalTag := baseTag
		suffix := 2
		for {
			if _, exists := usedTags[strings.ToLower(finalTag)]; !exists {
				break
			}
			finalTag = fmt.Sprintf("%s (%d)", baseTag, suffix)
			suffix++
		}
		usedTags[strings.ToLower(finalTag)] = struct{}{}

		cloned := make(Outbound, len(ob))
		for k, v := range ob {
			cloned[k] = v
		}
		cloned["tag"] = finalTag
		cloned["server_port"] = port
		result = append(result, cloned)
	}
	return result, dups, skipped, warnings
}

// FilterOutbounds filters outbounds by optional include and exclude regexes.
func FilterOutbounds(outbounds []Outbound, includeRegex, excludeRegex string) ([]Outbound, error) {
	var incRe, excRe *regexp.Regexp
	var err error
	if strings.TrimSpace(includeRegex) != "" {
		if incRe, err = spec.CompileCompatRegex(includeRegex); err != nil {
			return nil, fmt.Errorf("некорректный include-regex: %w", err)
		}
	}
	if strings.TrimSpace(excludeRegex) != "" {
		if excRe, err = spec.CompileCompatRegex(excludeRegex); err != nil {
			return nil, fmt.Errorf("некорректный exclude-regex: %w", err)
		}
	}
	filtered := make([]Outbound, 0, len(outbounds))
	for _, ob := range outbounds {
		tag, _ := ob["tag"].(string)
		if incRe != nil && !incRe.MatchString(tag) {
			continue
		}
		if excRe != nil && excRe.MatchString(tag) {
			continue
		}
		filtered = append(filtered, ob)
	}
	return filtered, nil
}

// SelectVpnNodes applies include/exclude filters with fallback to all nodes if nothing remains.
func SelectVpnNodes(s *spec.Spec, outbounds []Outbound, includeRegex, excludeRegex string) ([]Outbound, error) {
	if len(outbounds) == 0 {
		return []Outbound{}, nil
	}
	exc := excludeRegex
	if strings.TrimSpace(exc) == "" && s != nil {
		exc = s.DefaultExcludeNodeRegex
	}
	filtered, err := FilterOutbounds(outbounds, includeRegex, exc)
	if err != nil {
		return nil, err
	}
	if len(filtered) == 0 {
		return outbounds, nil
	}
	return filtered, nil
}

// SelectGooglePreferredNodes picks non-excluded US/UK nodes preferred for Google AI / Gemini.
func SelectGooglePreferredNodes(s *spec.Spec, outbounds []Outbound) []Outbound {
	if s == nil || len(outbounds) == 0 {
		return nil
	}
	excRe := s.DefaultExcludeRegex()
	prefRe := s.GooglePreferredRegex()
	if prefRe == nil {
		return nil
	}
	var out []Outbound
	for _, ob := range outbounds {
		tag, _ := ob["tag"].(string)
		if strings.TrimSpace(tag) == "" {
			continue
		}
		if excRe != nil && excRe.MatchString(tag) {
			continue
		}
		if prefRe.MatchString(tag) {
			out = append(out, ob)
		}
	}
	return out
}

// ---- Clash YAML parser (using gopkg.in/yaml.v3) ----

type clashDoc struct {
	Proxies []map[string]any `yaml:"proxies"`
}

func parseClashYAML(rawYAML string) ([]Outbound, int, int, []string) {
	var doc clashDoc
	if err := yaml.Unmarshal([]byte(rawYAML), &doc); err != nil {
		return nil, 0, 1, []string{fmt.Sprintf("ошибка разбора Clash YAML: %s", err.Error())}
	}
	total := len(doc.Proxies)
	var out []Outbound
	var warnings []string
	skipped := 0
	for i, rawProxy := range doc.Proxies {
		p := lowerKeysMap(rawProxy)
		ob, err := convertClashProxy(p)
		if err != nil {
			skipped++
			name := SanitizeTag(anyToString(p["name"]))
			if name == "" {
				name = fmt.Sprintf("#%d", i+1)
			}
			warnings = append(warnings, fmt.Sprintf("Clash proxy %s: %s", name, err.Error()))
			continue
		}
		out = append(out, ob)
	}
	return out, total, skipped, warnings
}

func lowerKeysMap(in map[string]any) map[string]any {
	out := make(map[string]any, len(in))
	for k, v := range in {
		lk := strings.ToLower(strings.TrimSpace(k))
		out[lk] = lowerKeysValue(v)
	}
	return out
}

func lowerKeysValue(v any) any {
	switch tv := v.(type) {
	case map[string]any:
		return lowerKeysMap(tv)
	case map[any]any:
		m := make(map[string]any, len(tv))
		for k, val := range tv {
			m[strings.ToLower(strings.TrimSpace(anyToString(k)))] = lowerKeysValue(val)
		}
		return m
	case []any:
		s := make([]any, len(tv))
		for i, item := range tv {
			s[i] = lowerKeysValue(item)
		}
		return s
	default:
		return v
	}
}

func asMap(v any) map[string]any {
	if m, ok := v.(map[string]any); ok {
		return m
	}
	return nil
}

func buildClashTLS(sni string, skipCert bool, fp string, alpnList []string, reality map[string]any) map[string]any {
	tlsObj := map[string]any{
		"enabled":     true,
		"server_name": sni,
	}
	if skipCert {
		tlsObj["insecure"] = true
	}
	if reality != nil {
		tlsObj["utls"] = map[string]any{
			"enabled":     true,
			"fingerprint": firstNonEmpty(fp, "chrome"),
		}
		tlsObj["reality"] = reality
	} else if fp != "" {
		tlsObj["utls"] = map[string]any{
			"enabled":     true,
			"fingerprint": fp,
		}
	}
	if len(alpnList) > 0 {
		tlsObj["alpn"] = alpnList
	}
	return tlsObj
}

func convertClashProxy(p map[string]any) (Outbound, error) {
	pType := strings.ToLower(strings.TrimSpace(anyToString(p["type"])))
	server := strings.TrimSpace(anyToString(p["server"]))
	if IsStubHost(server) {
		return nil, fmt.Errorf("пропущен служебный хост %q", server)
	}

	port := 443
	if rawPort, exists := p["port"]; exists && rawPort != nil {
		ps := strings.TrimSpace(anyToString(rawPort))
		if ps != "" {
			parsedPort, err := parseStrictPort(ps)
			if err != nil {
				return nil, err
			}
			port = parsedPort
		}
	}

	name := SanitizeTag(anyToString(p["name"]))
	tag := firstNonEmpty(name, fmt.Sprintf("%s:%d", server, port))

	netType := strings.ToLower(strings.TrimSpace(anyToString(p["network"])))
	wsOpts := asMap(p["ws-opts"])
	wsHeaders := asMap(wsOpts["headers"])
	grpcOpts := asMap(p["grpc-opts"])
	h2Opts := asMap(p["h2-opts"])
	httpOpts := asMap(p["http-opts"])
	httpHeaders := asMap(httpOpts["headers"])
	huOpts := asMap(p["httpupgrade-opts"])

	pathVal := anyToString(wsOpts["path"])
	hostVal := anyToString(wsHeaders["host"])
	var hostList []string
	if netType == "h2" || netType == "http" {
		if h2Path := anyToString(h2Opts["path"]); h2Path != "" {
			pathVal = h2Path
		} else if hp := anyToStringSlice(httpOpts["path"]); len(hp) > 0 {
			pathVal = hp[0]
		}
		if hl := anyToStringSlice(h2Opts["host"]); len(hl) > 0 {
			hostList = hl
		} else if hl := anyToStringSlice(httpHeaders["host"]); len(hl) > 0 {
			hostList = hl
		}
	} else if netType == "httpupgrade" && huOpts != nil {
		if hp := anyToString(huOpts["path"]); hp != "" {
			pathVal = hp
		}
		if hh := anyToString(huOpts["host"]); hh != "" {
			hostVal = hh
		}
	}
	grpcSvc := firstNonEmpty(anyToString(grpcOpts["grpc-service-name"]), anyToString(grpcOpts["service-name"]))

	alpnList := anyToStringSlice(p["alpn"])
	fp := strings.TrimSpace(anyToString(p["client-fingerprint"]))
	skipCert := anyToBool(p["skip-cert-verify"])

	switch pType {
	case "vless":
		uuid := strings.TrimSpace(anyToString(p["uuid"]))
		if uuid == "" {
			return nil, fmt.Errorf("пустой uuid")
		}
		ob := Outbound{
			"type":        "vless",
			"tag":         tag,
			"server":      server,
			"server_port": port,
			"uuid":        uuid,
		}
		if flow := strings.TrimSpace(anyToString(p["flow"])); flow != "" {
			ob["flow"] = flow
		}
		sni := firstNonEmpty(anyToString(p["servername"]), anyToString(p["sni"]), hostVal, server)
		ro := asMap(p["reality-opts"])
		if ro != nil {
			pbk := strings.TrimSpace(anyToString(ro["public-key"]))
			if pbk == "" {
				return nil, fmt.Errorf("отсутствует reality-opts.public-key")
			}
			reality := map[string]any{
				"enabled":    true,
				"public_key": pbk,
			}
			if sid := strings.TrimSpace(anyToString(ro["short-id"])); sid != "" {
				reality["short_id"] = sid
			}
			ob["tls"] = buildClashTLS(sni, skipCert, fp, alpnList, reality)
		} else if anyToBool(p["tls"]) {
			ob["tls"] = buildClashTLS(sni, skipCert, fp, alpnList, nil)
		}
		tr, err := buildTransport(firstNonEmpty(netType, "tcp"), pathVal, hostVal, grpcSvc, hostList)
		if err != nil {
			return nil, err
		}
		if tr != nil {
			ob["transport"] = tr
		}
		return ob, nil

	case "trojan":
		pass := anyToString(p["password"])
		if strings.TrimSpace(pass) == "" {
			return nil, fmt.Errorf("пустой password")
		}
		sni := firstNonEmpty(anyToString(p["sni"]), anyToString(p["servername"]), hostVal, server)
		ob := Outbound{
			"type":        "trojan",
			"tag":         tag,
			"server":      server,
			"server_port": port,
			"password":    pass,
			"tls":         buildClashTLS(sni, skipCert, fp, alpnList, nil),
		}
		tr, err := buildTransport(firstNonEmpty(netType, "tcp"), pathVal, hostVal, grpcSvc, hostList)
		if err != nil {
			return nil, err
		}
		if tr != nil {
			ob["transport"] = tr
		}
		return ob, nil

	case "ss", "shadowsocks":
		method := firstNonEmpty(anyToString(p["cipher"]), anyToString(p["method"]))
		pass := anyToString(p["password"])
		if method == "" || pass == "" {
			return nil, fmt.Errorf("пустой cipher/password")
		}
		return Outbound{
			"type":        "shadowsocks",
			"tag":         tag,
			"server":      server,
			"server_port": port,
			"method":      method,
			"password":    pass,
		}, nil

	case "vmess":
		uuid := strings.TrimSpace(anyToString(p["uuid"]))
		if uuid == "" {
			return nil, fmt.Errorf("пустой uuid")
		}
		scy := firstNonEmpty(anyToString(p["cipher"]), anyToString(p["security"]), "auto")
		aid, _ := anyToInt(p["alterid"])
		ob := Outbound{
			"type":        "vmess",
			"tag":         tag,
			"server":      server,
			"server_port": port,
			"uuid":        uuid,
			"security":    scy,
			"alter_id":    aid,
		}
		if anyToBool(p["tls"]) {
			sni := firstNonEmpty(anyToString(p["servername"]), anyToString(p["sni"]), hostVal, server)
			ob["tls"] = buildClashTLS(sni, skipCert, fp, alpnList, nil)
		}
		tr, err := buildTransport(firstNonEmpty(netType, "tcp"), pathVal, hostVal, grpcSvc, hostList)
		if err != nil {
			return nil, err
		}
		if tr != nil {
			ob["transport"] = tr
		}
		return ob, nil

	case "hysteria2", "hy2":
		pass := anyToString(p["password"])
		if strings.TrimSpace(pass) == "" {
			return nil, fmt.Errorf("пустой password")
		}
		sni := firstNonEmpty(anyToString(p["sni"]), anyToString(p["servername"]), server)
		ob := Outbound{
			"type":        "hysteria2",
			"tag":         tag,
			"server":      server,
			"server_port": port,
			"password":    pass,
			"tls":         buildClashTLS(sni, skipCert, "", alpnList, nil),
		}
		if strings.EqualFold(strings.TrimSpace(anyToString(p["obfs"])), "salamander") {
			if opw := anyToString(p["obfs-password"]); strings.TrimSpace(opw) != "" {
				ob["obfs"] = map[string]any{
					"type":     "salamander",
					"password": opw,
				}
			}
		}
		return ob, nil

	default:
		return nil, fmt.Errorf("неподдерживаемый тип прокси %q", pType)
	}
}

func anyToString(v any) string {
	switch tv := v.(type) {
	case nil:
		return ""
	case string:
		return tv
	case int:
		return strconv.Itoa(tv)
	case int64:
		return strconv.FormatInt(tv, 10)
	case uint64:
		return strconv.FormatUint(tv, 10)
	case float64:
		if tv == float64(int64(tv)) {
			return strconv.FormatInt(int64(tv), 10)
		}
		return strconv.FormatFloat(tv, 'f', -1, 64)
	case bool:
		if tv {
			return "true"
		}
		return "false"
	default:
		return fmt.Sprintf("%v", tv)
	}
}

func anyToInt(v any) (int, bool) {
	switch tv := v.(type) {
	case int:
		return tv, true
	case int64:
		return int(tv), true
	case uint64:
		if tv > math.MaxInt {
			return 0, false
		}
		return int(tv), true
	case float64:
		return int(tv), true
	case string:
		n, err := strconv.Atoi(strings.TrimSpace(tv))
		return n, err == nil
	default:
		return 0, false
	}
}

func anyToBool(v any) bool {
	switch tv := v.(type) {
	case bool:
		return tv
	case int:
		return tv != 0
	case int64:
		return tv != 0
	case float64:
		return tv != 0
	case string:
		return isTruthy(tv)
	default:
		return false
	}
}

func anyToStringSlice(v any) []string {
	switch tv := v.(type) {
	case nil:
		return nil
	case []string:
		var out []string
		for _, item := range tv {
			if t := strings.TrimSpace(item); t != "" {
				out = append(out, t)
			}
		}
		return out
	case []any:
		var out []string
		for _, item := range tv {
			if t := strings.TrimSpace(anyToString(item)); t != "" {
				out = append(out, t)
			}
		}
		return out
	case string:
		return splitCSV(tv)
	default:
		return nil
	}
}
