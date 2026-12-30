package config

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"fmt"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"time"

	"chroxy-core/internal/ike"
	"chroxy-core/internal/spec"
	"chroxy-core/internal/subparse"
)

// AiServiceSetting describes per-service AI node & kill-switch configuration (legacy/profile format).
type AiServiceSetting struct {
	Auto       *bool  `json:"auto,omitempty"`
	Node       string `json:"node,omitempty"`
	KillSwitch *bool  `json:"killswitch,omitempty"`
}

// Settings captures both canonical Go-core setting names and legacy macOS/Windows field aliases.
type Settings struct {
	Mode                string                      `json:"mode,omitempty"`
	GlobalVpnMode       *bool                       `json:"global_vpn_mode,omitempty"`
	BlockAds            *bool                       `json:"block_ads,omitempty"`
	AdsBlockEnabled     *bool                       `json:"ads_block_enabled,omitempty"`
	StrictRoute         *bool                       `json:"strict_route,omitempty"`
	WorkVpnEnabled      *bool                       `json:"work_vpn_enabled,omitempty"`
	WorkVpnAutoHost     *bool                       `json:"work_vpn_auto_host,omitempty"`
	WorkVpnHost         string                      `json:"work_vpn_host,omitempty"`
	WorkVpnPool         []string                    `json:"work_vpn_pool,omitempty"`
	WorkVpnSubnet       string                      `json:"work_vpn_subnet,omitempty"`
	WorkVpnCheckHost    string                      `json:"work_vpn_check_host,omitempty"`
	WorkVpnResolvedIPs  []string                    `json:"work_vpn_resolved_ips,omitempty"`
	ResolveWorkHosts    *bool                       `json:"resolve_work_hosts,omitempty"`
	AiSeparateNode      *bool                       `json:"ai_separate_node,omitempty"`
	AiDedicatedEnabled  *bool                       `json:"ai_dedicated_enabled,omitempty"`
	AiKillSwitch        *bool                       `json:"ai_kill_switch,omitempty"`
	AiKillswitchEnabled *bool                       `json:"ai_killswitch_enabled,omitempty"`
	AiSelectedNode      string                      `json:"ai_selected_node,omitempty"`
	AiNode              string                      `json:"ai_node,omitempty"`
	AiServiceNodes      map[string]string           `json:"ai_service_nodes,omitempty"`
	AiServiceKillSwitch map[string]bool             `json:"ai_service_kill_switch,omitempty"`
	AiServices          map[string]AiServiceSetting `json:"ai_services,omitempty"`
	IncludeNodeRegex    string                      `json:"include_node_regex,omitempty"`
	ExcludeNodeRegex    string                      `json:"exclude_node_regex,omitempty"`
	ClashSecret         string                      `json:"clash_secret,omitempty"`
	LogLevel            string                      `json:"log_level,omitempty"`
	TunAddress          string                      `json:"tun_address,omitempty"`
	TunInterface        string                      `json:"tun_interface,omitempty"`
	ClashListen         string                      `json:"clash_listen,omitempty"`
	DnsDirectMode       string                      `json:"dns_direct_mode,omitempty"`
	DnsDirectServer     string                      `json:"dns_direct_server,omitempty"`
	AiDnsListen         string                      `json:"ai_dns_listen,omitempty"`
	AiDnsUpstreamPort   int                         `json:"ai_dns_upstream_port,omitempty"`
}

// Lists holds user-defined domain and application routing lists.
type Lists struct {
	DirectDomains []string `json:"direct_domains,omitempty"`
	VpnDomains    []string `json:"vpn_domains,omitempty"`
	WorkDomains   []string `json:"work_domains,omitempty"`
	AiDomains     []string `json:"ai_domains,omitempty"`
	DirectApps    []string `json:"direct_apps,omitempty"`

	// Short aliases matching exported profile JSON.
	Direct []string `json:"direct,omitempty"`
	Vpn    []string `json:"vpn,omitempty"`
	Work   []string `json:"work,omitempty"`
	Ai     []string `json:"ai,omitempty"`
	Apps   []string `json:"apps,omitempty"`
}

// BuildRequest is the input JSON for `chroxy-core build-config`.
type BuildRequest struct {
	Platform        string              `json:"platform"`
	Outbounds       []subparse.Outbound `json:"outbounds,omitempty"`
	RawSubscription string              `json:"raw_subscription,omitempty"`
	Settings        Settings            `json:"settings"`
	Lists           Lists               `json:"lists"`
	RulesDir        string              `json:"rules_dir,omitempty"`
	AvailableRules  []string            `json:"available_rules,omitempty"`
	CacheDbPath     string              `json:"cache_db_path,omitempty"`
	LogPath         string              `json:"log_path,omitempty"`
}

// BuildSummary holds stats about the generated sing-box configuration.
type BuildSummary struct {
	Platform     string `json:"platform"`
	TotalNodes   int    `json:"total_nodes"`
	AutoNodes    int    `json:"auto_nodes"`
	VpnDomains   int    `json:"vpn_domains"`
	DirectCount  int    `json:"direct_count"`
	AiDomains    int    `json:"ai_domains"`
	AiTarget     string `json:"ai_target"`
	AiNodeName   string `json:"ai_node_name"`
	AiKillSwitch bool   `json:"ai_kill_switch"`
	DirectApps   int    `json:"direct_apps"`
	AdsBlock     bool   `json:"ads_block"`
	GlobalVpn    bool   `json:"global_vpn"`
	RuleSets     int    `json:"rule_sets"`
}

// BuildOutput pairs the generated sing-box JSON map with summary metadata.
type BuildOutput struct {
	Config  map[string]any `json:"config"`
	Summary BuildSummary   `json:"summary"`
}

var reProxyScheme = regexp.MustCompile(`(?i)^(vless|ss|trojan|vmess|hysteria2|hy2)://`)

func normalizePlatform(raw string) string {
	switch strings.ToLower(strings.TrimSpace(raw)) {
	case "windows", "win", "win32", "win64":
		return "windows"
	default:
		return "macos"
	}
}

func boolOr(p *bool, def bool) bool {
	if p == nil {
		return def
	}
	return *p
}

func firstNonEmpty(vals ...string) string {
	for _, v := range vals {
		if t := strings.TrimSpace(v); t != "" {
			return t
		}
	}
	return ""
}

func randomSecretHex(nBytes int) string {
	b := make([]byte, nBytes)
	_, _ = rand.Read(b)
	return hex.EncodeToString(b)
}

// EffectiveGlobalMode returns whether global VPN mode is enabled.
func (st *Settings) EffectiveGlobalMode() bool {
	if strings.EqualFold(strings.TrimSpace(st.Mode), "global") {
		return true
	}
	return boolOr(st.GlobalVpnMode, false)
}

// EffectiveAdsBlock returns whether ad-blocking is enabled.
func (st *Settings) EffectiveAdsBlock() bool {
	if st.BlockAds != nil {
		return *st.BlockAds
	}
	return boolOr(st.AdsBlockEnabled, false)
}

// EffectiveAiDedicated returns whether separate/dedicated AI node settings are active.
func (st *Settings) EffectiveAiDedicated() bool {
	if st.AiSeparateNode != nil {
		return *st.AiSeparateNode
	}
	return boolOr(st.AiDedicatedEnabled, false)
}

// EffectiveAiKillSwitch returns whether global or any per-service AI Kill-Switch is active.
func (st *Settings) EffectiveAiKillSwitch(s *spec.Spec) bool {
	if boolOr(st.AiKillSwitch, false) || boolOr(st.AiKillswitchEnabled, false) {
		return true
	}
	for _, v := range st.AiServiceKillSwitch {
		if v {
			return true
		}
	}
	if st.EffectiveAiDedicated() && len(st.AiServices) > 0 {
		for _, svc := range s.AiServices {
			if cfg, ok := st.AiServices[svc.ID]; ok && boolOr(cfg.KillSwitch, false) {
				return true
			}
		}
	}
	return false
}

// EffectiveWorkHost returns the normalized work VPN host or spec default.
func (st *Settings) EffectiveWorkHost(s *spec.Spec) string {
	if h := spec.NormalizeHost(st.WorkVpnHost); h != "" {
		return h
	}
	if pool := st.EffectiveWorkPool(s); len(pool) > 0 {
		return pool[0]
	}
	if s != nil {
		return spec.NormalizeHost(s.WorkVpnHostDefault)
	}
	return ""
}

// EffectiveWorkPool returns the normalized pool of IKEv2 gateway hosts.
func (st *Settings) EffectiveWorkPool(s *spec.Spec) []string {
	pool := spec.NormalizeHostList(st.WorkVpnPool)
	if len(pool) > 0 {
		return pool
	}
	if s != nil && len(s.WorkVpnPool) > 0 {
		return spec.NormalizeHostList(s.WorkVpnPool)
	}
	if h := spec.NormalizeHost(st.WorkVpnHost); h != "" && spec.IsValidHostOrIP(h) {
		return []string{h}
	}
	return nil
}

// EffectiveWorkSubnet returns the normalized IPv4 CIDR subnet for the secondary IKEv2 VPN.
func (st *Settings) EffectiveWorkSubnet(s *spec.Spec) string {
	if cidr := spec.NormalizeIPv4CIDR(st.WorkVpnSubnet); cidr != "" {
		return cidr
	}
	if s != nil {
		return spec.NormalizeIPv4CIDR(s.WorkVpnSubnet)
	}
	return ""
}

// EffectiveWorkCheckHost returns the normalized optional check host for the secondary IKEv2 VPN.
func (st *Settings) EffectiveWorkCheckHost(s *spec.Spec) string {
	if h := spec.NormalizeHost(st.WorkVpnCheckHost); h != "" && spec.IsValidHostOrIP(h) {
		return h
	}
	if s != nil {
		return spec.NormalizeHost(s.WorkVpnCheckHostDefault)
	}
	return ""
}

func sanitizeDirectApps(items []string, platform string) []string {
	seen := make(map[string]struct{}, len(items))
	out := make([]string, 0, len(items))
	for _, raw := range items {
		s := strings.TrimSpace(raw)
		s = strings.Trim(s, `"'`)
		if s == "" {
			continue
		}
		if platform == "windows" {
			s = strings.ReplaceAll(s, `\`, "/")
			if idx := strings.LastIndexByte(s, '/'); idx >= 0 {
				s = s[idx+1:]
			}
			s = strings.ToLower(strings.TrimSpace(s))
		} else {
			if idx := strings.LastIndexByte(s, '/'); idx >= 0 {
				s = s[idx+1:]
			}
			if strings.HasSuffix(strings.ToLower(s), ".app") {
				s = s[:len(s)-4]
			}
			s = strings.TrimSpace(s)
		}
		if s == "" {
			continue
		}
		key := strings.ToLower(s)
		if _, ok := seen[key]; ok {
			continue
		}
		seen[key] = struct{}{}
		out = append(out, s)
	}
	return out
}

func cleanOutboundNumbers(ob subparse.Outbound) subparse.Outbound {
	out := make(subparse.Outbound, len(ob))
	for k, v := range ob {
		if (k == "server_port" || k == "alter_id") && v != nil {
			if fv, ok := v.(float64); ok {
				out[k] = int(fv)
				continue
			}
		}
		out[k] = v
	}
	return out
}

func resolveAiNodeSpec(
	s *spec.Spec,
	nodeSpec string,
	prefix string,
	allTags []string,
	usedTags map[string]struct{},
) (string, subparse.Outbound, error) {
	trimmed := strings.TrimSpace(nodeSpec)
	if reProxyScheme.MatchString(trimmed) {
		ob, err := subparse.ParseSingleURI(trimmed)
		if err != nil {
			return "", nil, fmt.Errorf("Не удалось разобрать ссылку узла ИИ (%s): %w", prefix, err)
		}
		obTag, _ := ob["tag"].(string)
		if strings.TrimSpace(obTag) == "" {
			obTag = "Node"
		}
		baseTag := fmt.Sprintf("%s: %s", prefix, obTag)
		candTag := baseTag
		idx := 2
		for {
			if _, exists := usedTags[strings.ToLower(candTag)]; !exists {
				break
			}
			candTag = fmt.Sprintf("%s (%d)", baseTag, idx)
			idx++
		}
		usedTags[strings.ToLower(candTag)] = struct{}{}
		ob["tag"] = candTag
		return candTag, ob, nil
	}

	lowSpec := strings.ToLower(trimmed)
	for _, t := range allTags {
		if strings.ToLower(t) == lowSpec {
			return t, nil, nil
		}
	}
	for _, t := range allTags {
		if strings.Contains(strings.ToLower(t), lowSpec) {
			return t, nil, nil
		}
	}
	if re, err := spec.CompileCompatRegex(trimmed); err == nil {
		for _, t := range allTags {
			if re.MatchString(t) {
				return t, nil, nil
			}
		}
	}
	sample := allTags
	if len(sample) > 8 {
		sample = sample[:8]
	}
	return "", nil, fmt.Errorf("Не найден узел для %s по '%s'. Доступны: %s", prefix, trimmed, strings.Join(sample, ", "))
}

func makeAiSelector(tag, defaultTag string, allTags []string) map[string]any {
	outTags := make([]string, 0, len(allTags)+2)
	seen := make(map[string]struct{}, len(allTags)+2)
	add := func(t string) {
		low := strings.ToLower(t)
		if _, ok := seen[low]; !ok {
			seen[low] = struct{}{}
			outTags = append(outTags, t)
		}
	}
	add(defaultTag)
	add("VPN-auto")
	for _, t := range allTags {
		add(t)
	}
	return map[string]any{
		"type":                        "selector",
		"tag":                         tag,
		"outbounds":                   outTags,
		"default":                     defaultTag,
		"interrupt_exist_connections": true,
	}
}

// Build generates a complete, valid sing-box 1.14.12 configuration JSON object.
func Build(ctx context.Context, s *spec.Spec, req BuildRequest) (*BuildOutput, error) {
	platform := normalizePlatform(req.Platform)
	st := req.Settings

	// 1. Resolve outbounds (either provided directly or parsed from raw_subscription)
	var allNodes []subparse.Outbound
	if len(req.Outbounds) > 0 {
		allNodes = make([]subparse.Outbound, 0, len(req.Outbounds))
		for _, ob := range req.Outbounds {
			allNodes = append(allNodes, cleanOutboundNumbers(ob))
		}
	} else if strings.TrimSpace(req.RawSubscription) != "" {
		parsed, err := subparse.ParseSubscription(s, req.RawSubscription, subparse.ParseOptions{
			IncludeRegex:     st.IncludeNodeRegex,
			ExcludeRegex:     st.ExcludeNodeRegex,
			UseDefaultFilter: true,
		})
		if err != nil {
			return nil, err
		}
		allNodes = parsed.Outbounds
	}
	if len(allNodes) == 0 {
		return nil, fmt.Errorf("Подписка не содержит распознанных рабочих узлов (vless/ss/trojan/vmess/hysteria2 или Clash YAML).")
	}

	autoNodes, err := subparse.SelectVpnNodes(s, allNodes, st.IncludeNodeRegex, st.ExcludeNodeRegex)
	if err != nil {
		return nil, err
	}
	allTags := make([]string, 0, len(allNodes))
	for _, ob := range allNodes {
		if t, ok := ob["tag"].(string); ok && t != "" {
			allTags = append(allTags, t)
		}
	}
	autoTags := make([]string, 0, len(autoNodes))
	for _, ob := range autoNodes {
		if t, ok := ob["tag"].(string); ok && t != "" {
			autoTags = append(autoTags, t)
		}
	}

	// 2. Determine available .srs rule sets
	availSet := make(map[string]struct{}, len(s.RuleSetOrder))
	if req.AvailableRules != nil {
		for _, tag := range req.AvailableRules {
			if t := strings.TrimSpace(tag); t != "" {
				availSet[t] = struct{}{}
			}
		}
	} else if strings.TrimSpace(req.RulesDir) != "" {
		for _, tag := range s.RuleSetOrder {
			p := filepath.Join(req.RulesDir, tag+".srs")
			if fi, statErr := os.Stat(p); statErr == nil && fi.Size() > 0 {
				availSet[tag] = struct{}{}
			}
		}
	}
	hasRule := func(tag string) bool {
		_, ok := availSet[tag]
		return ok
	}
	availVpnRuleSets := make([]string, 0, len(s.VpnRuleSetTags))
	for _, tag := range s.VpnRuleSetTags {
		if hasRule(tag) {
			availVpnRuleSets = append(availVpnRuleSets, tag)
		}
	}

	// 3. Domain & app lists
	workEnabled := boolOr(st.WorkVpnEnabled, false)
	workAutoHost := boolOr(st.WorkVpnAutoHost, workEnabled)
	workHost := st.EffectiveWorkHost(s)
	workPool := st.EffectiveWorkPool(s)
	workSubnet := st.EffectiveWorkSubnet(s)
	workCheckHost := st.EffectiveWorkCheckHost(s)
	workHostIsIP := spec.IsValidIPv4(workHost)

	directSeen := make(map[string]struct{})
	directDomains := make([]string, 0, 32)
	addDirect := func(raw string) {
		d := spec.NormalizeDomain(raw)
		if d == "" {
			return
		}
		if _, ok := directSeen[d]; !ok {
			directSeen[d] = struct{}{}
			directDomains = append(directDomains, d)
		}
	}
	if workEnabled {
		if workCheckHost != "" && !spec.IsValidIPv4(workCheckHost) {
			addDirect(workCheckHost)
		}
		if !workHostIsIP && workHost != "" {
			addDirect(workHost)
		}
		if workAutoHost {
			for _, ph := range workPool {
				if !spec.IsValidIPv4(ph) {
					addDirect(ph)
				}
			}
		}
	}
	for _, d := range append(append([]string{}, req.Lists.DirectDomains...), req.Lists.Direct...) {
		addDirect(d)
	}

	aiSeen := make(map[string]struct{})
	aiDomains := make([]string, 0, 128)
	addAI := func(raw string) {
		d := spec.NormalizeDomain(raw)
		if d == "" {
			return
		}
		if _, isDir := directSeen[d]; isDir {
			return
		}
		if _, ok := aiSeen[d]; !ok {
			aiSeen[d] = struct{}{}
			aiDomains = append(aiDomains, d)
		}
	}
	for _, d := range append(append([]string{}, req.Lists.AiDomains...), req.Lists.Ai...) {
		addAI(d)
	}
	for _, svc := range s.AiServices {
		for _, d := range svc.Domains {
			addAI(d)
		}
	}

	vpnSeen := make(map[string]struct{})
	vpnDomains := make([]string, 0, 32)
	addVPN := func(raw string) {
		d := spec.NormalizeDomain(raw)
		if d == "" {
			return
		}
		if _, isDir := directSeen[d]; isDir {
			return
		}
		if _, isAI := aiSeen[d]; isAI {
			return
		}
		if _, ok := vpnSeen[d]; !ok {
			vpnSeen[d] = struct{}{}
			vpnDomains = append(vpnDomains, d)
		}
	}
	for _, d := range append(append([]string{}, req.Lists.WorkDomains...), req.Lists.Work...) {
		addVPN(d)
	}
	for _, d := range append(append([]string{}, req.Lists.VpnDomains...), req.Lists.Vpn...) {
		addVPN(d)
	}

	directApps := sanitizeDirectApps(append(append([]string{}, req.Lists.DirectApps...), req.Lists.Apps...), platform)
	adsBlock := st.EffectiveAdsBlock()
	globalVpn := st.EffectiveGlobalMode()

	// 4. TUN route_exclude_address
	exclSeen := make(map[string]struct{}, 32)
	excludeAddrs := make([]string, 0, 32)
	addExcl := func(cidr string) {
		if _, ok := exclSeen[cidr]; !ok {
			exclSeen[cidr] = struct{}{}
			excludeAddrs = append(excludeAddrs, cidr)
		}
	}
	for _, cidr := range []string{
		"127.0.0.0/8", "10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16", "100.64.0.0/10",
		"169.254.0.0/16", "224.0.0.0/4", "255.255.255.255/32",
	} {
		addExcl(cidr)
	}
	if workEnabled && workSubnet != "" {
		addExcl(workSubnet)
	}
	if workEnabled && workHostIsIP && !strings.HasPrefix(workHost, "198.19.") {
		addExcl(workHost + "/32")
	}
	for _, ip := range st.WorkVpnResolvedIPs {
		ipTrim := strings.TrimSpace(ip)
		if spec.IsValidIPv4(ipTrim) && !strings.HasPrefix(ipTrim, "198.19.") {
			addExcl(ipTrim + "/32")
		}
	}
	if workEnabled && boolOr(st.ResolveWorkHosts, false) {
		hostsToResolve := make([]string, 0, len(workPool)+1)
		if !workHostIsIP && workHost != "" {
			hostsToResolve = append(hostsToResolve, workHost)
		}
		if workAutoHost {
			hostsToResolve = append(hostsToResolve, workPool...)
		}
		if len(hostsToResolve) > 0 {
			resolved := ike.ResolveHostListIPv4(ctx, hostsToResolve, 1500*time.Millisecond)
			for _, h := range hostsToResolve {
				for _, ip := range resolved[spec.NormalizeHost(h)] {
					addExcl(ip + "/32")
				}
			}
		}
	}

	// 5. AI outbound resolution (per-service + legacy fallback)
	aiDedicated := st.EffectiveAiDedicated()
	aiKillSwitch := st.EffectiveAiKillSwitch(s)
	aiNodeSpec := firstNonEmpty(st.AiSelectedNode, st.AiNode)

	type customAiRoute struct {
		svc         spec.AiService
		selectorTag string
		defaultTag  string
	}
	var aiExtraOutbounds []subparse.Outbound
	var customAiRoutes []customAiRoute
	legacyAiTargetTag := ""

	usedTags := make(map[string]struct{}, len(allTags)+len(s.ReservedOutboundTags)+8)
	for _, rt := range s.ReservedOutboundTags {
		usedTags[strings.ToLower(rt)] = struct{}{}
	}
	for _, t := range allTags {
		usedTags[strings.ToLower(t)] = struct{}{}
	}

	if aiDedicated {
		hasPerServiceConfig := len(st.AiServices) > 0 || len(st.AiServiceNodes) > 0
		if hasPerServiceConfig {
			for _, svc := range s.AiServices {
				var manualSpec string
				if nodeVal, ok := st.AiServiceNodes[svc.ID]; ok {
					trimmed := strings.TrimSpace(nodeVal)
					if trimmed != "" && !strings.EqualFold(trimmed, "auto") {
						manualSpec = trimmed
					}
				} else if cfg, ok := st.AiServices[svc.ID]; ok && !boolOr(cfg.Auto, true) {
					manualSpec = strings.TrimSpace(cfg.Node)
					if manualSpec == "" {
						return nil, fmt.Errorf("Для %s снят автовыбор, но не указан узел.", svc.Label)
					}
				}
				if manualSpec == "" {
					continue
				}
				targetTag, extraOb, rErr := resolveAiNodeSpec(s, manualSpec, "AI "+svc.Label, allTags, usedTags)
				if rErr != nil {
					return nil, rErr
				}
				if extraOb != nil {
					aiExtraOutbounds = append(aiExtraOutbounds, extraOb)
				}
				customAiRoutes = append(customAiRoutes, customAiRoute{
					svc:         svc,
					selectorTag: svc.SelectorTag,
					defaultTag:  targetTag,
				})
			}
		}
		if len(customAiRoutes) == 0 && len(st.AiServices) == 0 && len(st.AiServiceNodes) == 0 && aiNodeSpec != "" {
			targetTag, extraOb, rErr := resolveAiNodeSpec(s, aiNodeSpec, "AI", allTags, usedTags)
			if rErr != nil {
				return nil, rErr
			}
			if extraOb != nil {
				aiExtraOutbounds = append(aiExtraOutbounds, extraOb)
			}
			legacyAiTargetTag = targetTag
		}
	}

	var googleAutoOutboundTags []string
	if legacyAiTargetTag == "" {
		existingSvc := make(map[string]struct{}, len(customAiRoutes))
		for _, cr := range customAiRoutes {
			existingSvc[cr.svc.ID] = struct{}{}
		}
		for _, svc := range s.AiServices {
			if _, ok := existingSvc[svc.ID]; ok {
				continue
			}
			if svc.ID == "gemini" {
				prefNodes := subparse.SelectGooglePreferredNodes(s, autoNodes)
				if len(prefNodes) > 0 {
					googleAutoOutboundTags = make([]string, 0, len(prefNodes))
					for _, ob := range prefNodes {
						if t, ok := ob["tag"].(string); ok {
							googleAutoOutboundTags = append(googleAutoOutboundTags, t)
						}
					}
					customAiRoutes = append(customAiRoutes, customAiRoute{
						svc:         svc,
						selectorTag: svc.SelectorTag,
						defaultTag:  "AI-GEMINI-auto",
					})
					continue
				}
			}
			customAiRoutes = append(customAiRoutes, customAiRoute{
				svc:         svc,
				selectorTag: svc.SelectorTag,
				defaultTag:  "VPN-auto",
			})
		}
	}

	aiRouteOutbound := "VPN"
	if legacyAiTargetTag != "" {
		aiRouteOutbound = "AI"
	}
	aiSummaryTag := aiRouteOutbound
	if len(customAiRoutes) > 0 {
		tags := make([]string, 0, len(customAiRoutes))
		for _, cr := range customAiRoutes {
			tags = append(tags, cr.selectorTag)
		}
		aiSummaryTag = strings.Join(tags, ",")
	}

	// 6. DNS rules & servers
	dnsRules := []map[string]any{
		{"action": "reject", "query_type": []string{"HTTPS", "SVCB"}},
		{"action": "route", "server": "dns-direct", "domain_suffix": directDomains},
	}
	if adsBlock && hasRule("ads") {
		dnsRules = append(dnsRules, map[string]any{"action": "reject", "rule_set": []string{"ads"}})
	}
	if len(aiDomains) > 0 {
		dnsRules = append(dnsRules, map[string]any{
			"action":        "route",
			"server":        "dns-fakeip",
			"query_type":    []string{"A"},
			"rewrite_ttl":   60,
			"domain_suffix": aiDomains,
		})
	}
	if hasRule("ai") {
		dnsRules = append(dnsRules, map[string]any{
			"action":      "route",
			"server":      "dns-fakeip",
			"query_type":  []string{"A"},
			"rewrite_ttl": 60,
			"rule_set":    []string{"ai"},
		})
	}
	if globalVpn {
		dnsRules = append(dnsRules, map[string]any{
			"action":      "route",
			"server":      "dns-fakeip",
			"query_type":  []string{"A"},
			"rewrite_ttl": 60,
		})
	} else {
		if len(vpnDomains) > 0 {
			dnsRules = append(dnsRules, map[string]any{
				"action":        "route",
				"server":        "dns-fakeip",
				"query_type":    []string{"A"},
				"rewrite_ttl":   60,
				"domain_suffix": vpnDomains,
			})
		}
		if hasRule("ru-only") {
			dnsRules = append(dnsRules, map[string]any{
				"action":   "route",
				"server":   "dns-direct",
				"rule_set": []string{"ru-only"},
			})
		}
		if len(availVpnRuleSets) > 0 {
			dnsRules = append(dnsRules, map[string]any{
				"action":      "route",
				"server":      "dns-fakeip",
				"query_type":  []string{"A"},
				"rewrite_ttl": 60,
				"rule_set":    availVpnRuleSets,
			})
		}
	}

	dnsDirectServer := firstNonEmpty(st.DnsDirectServer, "77.88.8.8")
	dnsMode := strings.ToLower(strings.TrimSpace(st.DnsDirectMode))
	if dnsMode == "" {
		if platform == "windows" {
			dnsMode = "udp"
		} else {
			dnsMode = "doh"
		}
	}
	var dnsDirectObj map[string]any
	if dnsMode == "udp" {
		dnsDirectObj = map[string]any{
			"type":        "udp",
			"tag":         "dns-direct",
			"server":      dnsDirectServer,
			"server_port": 53,
		}
	} else {
		dnsDirectObj = map[string]any{
			"type":        "https",
			"tag":         "dns-direct",
			"server":      dnsDirectServer,
			"server_port": 443,
			"path":        "/dns-query",
		}
	}
	dnsServers := []map[string]any{
		dnsDirectObj,
		{
			"type":        "fakeip",
			"tag":         "dns-fakeip",
			"inet4_range": "198.19.0.0/16",
		},
	}

	// 7. Outbounds
	outbounds := make([]any, 0, len(allNodes)+len(aiExtraOutbounds)+10)
	outbounds = append(outbounds, map[string]any{
		"type": "direct",
		"tag":  "direct-out",
	})
	for _, ob := range allNodes {
		outbounds = append(outbounds, ob)
	}
	for _, ob := range aiExtraOutbounds {
		outbounds = append(outbounds, ob)
	}
	outbounds = append(outbounds, map[string]any{
		"type":                        "urltest",
		"tag":                         "VPN-auto",
		"outbounds":                   autoTags,
		"url":                         "https://www.gstatic.com/generate_204",
		"interval":                    "3m",
		"tolerance":                   150,
		"idle_timeout":                "30m",
		"interrupt_exist_connections": false,
	})
	vpnSelectorOuts := make([]string, 0, len(allTags)+1)
	vpnSelectorOuts = append(vpnSelectorOuts, "VPN-auto")
	vpnSelectorOuts = append(vpnSelectorOuts, allTags...)
	outbounds = append(outbounds, map[string]any{
		"type":                        "selector",
		"tag":                         "VPN",
		"outbounds":                   vpnSelectorOuts,
		"default":                     "VPN-auto",
		"interrupt_exist_connections": true,
	})
	if len(googleAutoOutboundTags) > 0 {
		outbounds = append(outbounds, map[string]any{
			"type":                        "urltest",
			"tag":                         "AI-GEMINI-auto",
			"outbounds":                   googleAutoOutboundTags,
			"url":                         "https://www.gstatic.com/generate_204",
			"interval":                    "3m",
			"tolerance":                   150,
			"idle_timeout":                "30m",
			"interrupt_exist_connections": false,
		})
	}
	for _, cr := range customAiRoutes {
		outbounds = append(outbounds, makeAiSelector(cr.selectorTag, cr.defaultTag, allTags))
	}
	if legacyAiTargetTag != "" {
		outbounds = append(outbounds, makeAiSelector("AI", legacyAiTargetTag, allTags))
	}

	// 8. Route rules
	routeRules := []map[string]any{
		{"action": "sniff"},
		{"action": "hijack-dns", "protocol": "dns"},
	}
	if aiKillSwitch && platform == "windows" {
		routeRules = append(routeRules, map[string]any{
			"action":  "reject",
			"inbound": "ai-dns-in",
		})
	}
	routeRules = append(routeRules,
		map[string]any{"action": "route", "outbound": "direct-out", "ip_is_private": true},
		map[string]any{"action": "route", "outbound": "direct-out", "domain_suffix": directDomains},
	)
	if len(directApps) > 0 {
		routeRules = append(routeRules, map[string]any{
			"action":       "route",
			"outbound":     "direct-out",
			"process_name": directApps,
		})
	}
	if adsBlock && hasRule("ads") {
		routeRules = append(routeRules, map[string]any{
			"action":   "reject",
			"rule_set": []string{"ads"},
		})
	}
	for _, cr := range customAiRoutes {
		if len(cr.svc.Domains) > 0 {
			routeRules = append(routeRules,
				map[string]any{"action": "reject", "protocol": "quic", "domain_suffix": cr.svc.Domains},
				map[string]any{"action": "route", "outbound": cr.selectorTag, "domain_suffix": cr.svc.Domains},
			)
		}
		if len(cr.svc.CidrsV4) > 0 {
			routeRules = append(routeRules,
				map[string]any{"action": "reject", "protocol": "quic", "ip_cidr": cr.svc.CidrsV4},
				map[string]any{"action": "route", "outbound": cr.selectorTag, "ip_cidr": cr.svc.CidrsV4},
			)
		}
	}
	if len(aiDomains) > 0 {
		routeRules = append(routeRules, map[string]any{"action": "reject", "protocol": "quic", "domain_suffix": aiDomains})
	}
	if hasRule("ai") {
		routeRules = append(routeRules, map[string]any{"action": "reject", "protocol": "quic", "rule_set": []string{"ai"}})
	}
	if len(s.AiBlockedCidrsV4) > 0 {
		routeRules = append(routeRules, map[string]any{"action": "reject", "protocol": "quic", "ip_cidr": s.AiBlockedCidrsV4})
	}
	if len(aiDomains) > 0 {
		routeRules = append(routeRules, map[string]any{"action": "route", "outbound": aiRouteOutbound, "domain_suffix": aiDomains})
	}
	if hasRule("ai") {
		routeRules = append(routeRules, map[string]any{"action": "route", "outbound": aiRouteOutbound, "rule_set": []string{"ai"}})
	}
	if len(s.AiBlockedCidrsV4) > 0 {
		routeRules = append(routeRules, map[string]any{"action": "route", "outbound": aiRouteOutbound, "ip_cidr": s.AiBlockedCidrsV4})
	}
	if globalVpn {
		routeRules = append(routeRules, map[string]any{"action": "reject", "protocol": "quic"})
	} else {
		if len(vpnDomains) > 0 {
			routeRules = append(routeRules,
				map[string]any{"action": "reject", "protocol": "quic", "domain_suffix": vpnDomains},
				map[string]any{"action": "route", "outbound": "VPN", "domain_suffix": vpnDomains},
			)
		}
		if hasRule("ru-only") {
			routeRules = append(routeRules, map[string]any{"action": "route", "outbound": "direct-out", "rule_set": []string{"ru-only"}})
		}
		if len(availVpnRuleSets) > 0 {
			routeRules = append(routeRules,
				map[string]any{"action": "reject", "protocol": "quic", "rule_set": availVpnRuleSets},
				map[string]any{"action": "route", "outbound": "VPN", "rule_set": availVpnRuleSets},
			)
		}
	}

	// 9. Rule sets
	ruleSets := make([]map[string]any, 0, len(s.RuleSetOrder))
	rulesDirSlash := strings.TrimRight(strings.ReplaceAll(strings.TrimSpace(req.RulesDir), `\`, "/"), "/")
	for _, tag := range s.RuleSetOrder {
		if !hasRule(tag) {
			continue
		}
		if tag == "ads" && !adsBlock {
			continue
		}
		if globalVpn && tag != "ai" && tag != "ads" {
			continue
		}
		srsPath := tag + ".srs"
		if rulesDirSlash != "" {
			srsPath = rulesDirSlash + "/" + tag + ".srs"
		}
		ruleSets = append(ruleSets, map[string]any{
			"type":   "local",
			"tag":    tag,
			"format": "binary",
			"path":   srsPath,
		})
	}

	// 10. Inbounds & platform defaults
	defaultTunIf := "utun198"
	defaultClashListen := "127.0.0.1:19090"
	defaultStrictRoute := false
	defaultAiDnsListen := "127.0.0.1"
	defaultAiDnsPort := 16154
	defaultLogPath := "/Library/Logs/Chroxy/sing-box.log"
	defaultCacheDbPath := "/Library/Application Support/Chroxy/cache.db"
	if platform == "windows" {
		defaultTunIf = "chroxy-tun"
		defaultClashListen = "127.0.0.1:9090"
		defaultStrictRoute = false
		defaultAiDnsListen = "127.0.0.199"
		defaultAiDnsPort = 53
		defaultLogPath = "C:/ProgramData/Chroxy/logs/sing-box.log"
		defaultCacheDbPath = "C:/ProgramData/Chroxy/cache.db"
	}

	tunIf := firstNonEmpty(st.TunInterface, defaultTunIf)
	tunAddr := firstNonEmpty(st.TunAddress, "172.19.0.1/30")
	strictRoute := boolOr(st.StrictRoute, defaultStrictRoute)
	if platform == "windows" && aiKillSwitch {
		// Windows sing-tun strict_route installs WFP filters blocking Dnscache NRPT UDP/53 queries to 127.0.0.199:53.
		strictRoute = false
	}
	clashListen := firstNonEmpty(st.ClashListen, defaultClashListen)
	clashSecret := firstNonEmpty(st.ClashSecret, randomSecretHex(16))
	logLevel := firstNonEmpty(st.LogLevel, "warn")
	logPath := strings.ReplaceAll(firstNonEmpty(req.LogPath, defaultLogPath), `\`, "/")
	cacheDbPath := strings.ReplaceAll(firstNonEmpty(req.CacheDbPath, defaultCacheDbPath), `\`, "/")

	inbounds := []map[string]any{
		{
			"type":                  "tun",
			"tag":                   "tun-in",
			"interface_name":        tunIf,
			"address":               []string{tunAddr},
			"mtu":                   1500,
			"stack":                 "gvisor",
			"auto_route":            true,
			"strict_route":          strictRoute,
			"route_exclude_address": excludeAddrs,
		},
	}
	if aiKillSwitch {
		aiDnsListen := firstNonEmpty(st.AiDnsListen, defaultAiDnsListen)
		aiDnsPort := st.AiDnsUpstreamPort
		if aiDnsPort <= 0 {
			aiDnsPort = defaultAiDnsPort
		}
		inbounds = append(inbounds, map[string]any{
			"type":        "direct",
			"tag":         "ai-dns-in",
			"listen":      aiDnsListen,
			"listen_port": aiDnsPort,
		})
	}

	routeFinal := "direct-out"
	if globalVpn {
		routeFinal = "VPN"
	}

	cfg := map[string]any{
		"log": map[string]any{
			"level":     logLevel,
			"timestamp": true,
			"output":    logPath,
		},
		"dns": map[string]any{
			"servers":  dnsServers,
			"rules":    dnsRules,
			"final":    "dns-direct",
			"strategy": "ipv4_only",
			"timeout":  "10s",
		},
		"inbounds":  inbounds,
		"outbounds": outbounds,
		"route": map[string]any{
			"rules":                   routeRules,
			"rule_set":                ruleSets,
			"final":                   routeFinal,
			"auto_detect_interface":   true,
			"default_domain_resolver": "dns-direct",
		},
		"experimental": map[string]any{
			"cache_file": map[string]any{
				"enabled":      true,
				"path":         cacheDbPath,
				"store_fakeip": true,
			},
			"clash_api": map[string]any{
				"external_controller": clashListen,
				"secret":              clashSecret,
			},
		},
	}

	aiNodeName := legacyAiTargetTag
	if aiNodeName == "" {
		aiNodeName = aiSummaryTag
	}

	return &BuildOutput{
		Config: cfg,
		Summary: BuildSummary{
			Platform:     platform,
			TotalNodes:   len(allNodes),
			AutoNodes:    len(autoTags),
			VpnDomains:   len(vpnDomains),
			DirectCount:  len(directDomains),
			AiDomains:    len(aiDomains),
			AiTarget:     aiSummaryTag,
			AiNodeName:   aiNodeName,
			AiKillSwitch: aiKillSwitch,
			DirectApps:   len(directApps),
			AdsBlock:     adsBlock,
			GlobalVpn:    globalVpn,
			RuleSets:     len(ruleSets),
		},
	}, nil
}
