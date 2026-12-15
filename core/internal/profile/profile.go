package profile

import (
	"encoding/json"
	"fmt"
	"strings"
	"time"

	"chroxy-core/internal/spec"
)

// AiServiceConfig is the canonical per-service AI setting in an exported profile.
type AiServiceConfig struct {
	Auto         bool   `json:"auto"`
	Node         string `json:"node"`
	HasSavedLink bool   `json:"has_saved_link"`
	KillSwitch   bool   `json:"killswitch"`
}

// SafeSettings contains only shareable, secret-free Chroxy settings (and optional preset sub_url on import).
type SafeSettings struct {
	SubUrl              string                     `json:"sub_url,omitempty"`
	WorkVpnEnabled      bool                       `json:"work_vpn_enabled"`
	WorkVpnAutoHost     bool                       `json:"work_vpn_auto_host"`
	WorkVpnHost         string                     `json:"work_vpn_host"`
	WorkVpnPool         []string                   `json:"work_vpn_pool"`
	WorkVpnSubnet       string                     `json:"work_vpn_subnet"`
	WorkVpnCheckHost    string                     `json:"work_vpn_check_host"`
	AiDedicatedEnabled  bool                       `json:"ai_dedicated_enabled"`
	AiNode              string                     `json:"ai_node"`
	AiServices          map[string]AiServiceConfig `json:"ai_services"`
	AiKillswitchEnabled bool                       `json:"ai_killswitch_enabled"`
	TrayEnabled         bool                       `json:"tray_enabled"`
	AdsBlockEnabled     bool                       `json:"ads_block_enabled"`
	StrictRoute         bool                       `json:"strict_route"`
	IncludeNodeRegex    string                     `json:"include_node_regex"`
	ExcludeNodeRegex    string                     `json:"exclude_node_regex"`
	GlobalVpnMode       bool                       `json:"global_vpn_mode"`
}

// Lists holds normalized user routing lists.
type Lists struct {
	Direct []string `json:"direct"`
	VPN    []string `json:"vpn"`
	Work   []string `json:"work"`
	AI     []string `json:"ai"`
	Apps   []string `json:"apps"`
}

// Profile is the unified cross-platform Chroxy profile format.
type Profile struct {
	FormatVersion int          `json:"format_version"`
	AppVersion    string       `json:"app_version"`
	ExportedAt    string       `json:"exported_at"`
	IsTemplate    bool         `json:"is_template"`
	Settings      SafeSettings `json:"settings"`
	Lists         Lists        `json:"lists"`
}

type rawAiServiceConfig struct {
	Auto         *bool  `json:"auto"`
	Node         string `json:"node"`
	HasSavedLink *bool  `json:"has_saved_link"`
	KillSwitch   *bool  `json:"killswitch"`
}

type rawSettings struct {
	Mode                string                        `json:"mode"`
	SubUrl              string                        `json:"sub_url"`
	WorkVpnEnabled      *bool                         `json:"work_vpn_enabled"`
	WorkVpnAutoHost     *bool                         `json:"work_vpn_auto_host"`
	WorkVpnHost         string                        `json:"work_vpn_host"`
	WorkVpnPool         []string                      `json:"work_vpn_pool"`
	WorkVpnSubnet       string                        `json:"work_vpn_subnet"`
	WorkVpnCheckHost    string                        `json:"work_vpn_check_host"`
	AiDedicatedEnabled  *bool                         `json:"ai_dedicated_enabled"`
	AiSeparateNode      *bool                         `json:"ai_separate_node"`
	AiNode              string                        `json:"ai_node"`
	AiSelectedNode      string                        `json:"ai_selected_node"`
	AiServices          map[string]rawAiServiceConfig `json:"ai_services"`
	AiServiceNodes      map[string]string             `json:"ai_service_nodes"`
	AiServiceKillSwitch map[string]bool               `json:"ai_service_kill_switch"`
	AiKillswitchEnabled *bool                         `json:"ai_killswitch_enabled"`
	AiKillSwitch        *bool                         `json:"ai_kill_switch"`
	TrayEnabled         *bool                         `json:"tray_enabled"`
	AdsBlockEnabled     *bool                         `json:"ads_block_enabled"`
	BlockAds            *bool                         `json:"block_ads"`
	StrictRoute         *bool                         `json:"strict_route"`
	IncludeNodeRegex    string                        `json:"include_node_regex"`
	ExcludeNodeRegex    string                        `json:"exclude_node_regex"`
	GlobalVpnMode       *bool                         `json:"global_vpn_mode"`
}

type rawLists struct {
	Direct        []string `json:"direct"`
	VPN           []string `json:"vpn"`
	Work          []string `json:"work"`
	AI            []string `json:"ai"`
	Apps          []string `json:"apps"`
	DirectDomains []string `json:"direct_domains"`
	VpnDomains    []string `json:"vpn_domains"`
	WorkDomains   []string `json:"work_domains"`
	AiDomains     []string `json:"ai_domains"`
	DirectApps    []string `json:"direct_apps"`
}

type rawProfileEnvelope struct {
	FormatVersion *int         `json:"format_version"`
	AppVersion    string       `json:"app_version"`
	ExportedAt    string       `json:"exported_at"`
	IsTemplate    *bool        `json:"is_template"`
	Settings      *rawSettings `json:"settings"`
	Lists         *rawLists    `json:"lists"`
}

func boolOr(p *bool, def bool) bool {
	if p == nil {
		return def
	}
	return *p
}

func normalizeDomainSlice(a, b []string) []string {
	seen := make(map[string]struct{}, len(a)+len(b))
	out := make([]string, 0, len(a)+len(b))
	for _, list := range [][]string{a, b} {
		for _, item := range list {
			d := spec.NormalizeDomain(item)
			if d == "" {
				continue
			}
			if _, dup := seen[d]; dup {
				continue
			}
			seen[d] = struct{}{}
			out = append(out, d)
		}
	}
	return out
}

func normalizeAppSlice(a, b []string) []string {
	seen := make(map[string]struct{}, len(a)+len(b))
	out := make([]string, 0, len(a)+len(b))
	for _, list := range [][]string{a, b} {
		for _, raw := range list {
			if idx := strings.IndexByte(raw, '#'); idx >= 0 {
				raw = raw[:idx]
			}
			s := strings.TrimSpace(strings.Trim(strings.TrimSpace(raw), `"'`))
			if s == "" {
				continue
			}
			low := strings.ToLower(s)
			if _, dup := seen[low]; dup {
				continue
			}
			seen[low] = struct{}{}
			out = append(out, s)
		}
	}
	return out
}

// Normalize parses an arbitrary Chroxy profile or settings JSON payload, strips all
// credentials/URI secrets, applies canonical defaults, and optionally turns it into
// a shareable teammate template.
func Normalize(s *spec.Spec, rawJSON []byte, asTemplate bool) (*Profile, error) {
	trimmed := strings.TrimSpace(string(rawJSON))
	if trimmed == "" {
		return nil, fmt.Errorf("пустой JSON профиля")
	}

	var env rawProfileEnvelope
	if err := json.Unmarshal([]byte(trimmed), &env); err != nil {
		return nil, fmt.Errorf("файл не похож на профиль Chroxy: %w", err)
	}

	// Support passing raw AppSettings directly (without outer "settings" wrapper).
	var rs rawSettings
	if env.Settings != nil {
		rs = *env.Settings
	} else {
		_ = json.Unmarshal([]byte(trimmed), &rs)
	}

	var rl rawLists
	if env.Lists != nil {
		rl = *env.Lists
	}

	isTemplate := asTemplate || boolOr(env.IsTemplate, false)

	workPool := spec.NormalizeHostList(rs.WorkVpnPool)
	workHost := spec.NormalizeHost(rs.WorkVpnHost)
	if workHost != "" && !spec.IsValidHostOrIP(workHost) {
		workHost = ""
	}
	if workHost == "" && len(workPool) > 0 {
		workHost = workPool[0]
	}
	if workHost == "" && s != nil {
		workHost = spec.NormalizeHost(s.WorkVpnHostDefault)
	}

	workSubnet := spec.NormalizeIPv4CIDR(rs.WorkVpnSubnet)
	if workSubnet == "" && s != nil {
		workSubnet = spec.NormalizeIPv4CIDR(s.WorkVpnSubnet)
	}

	workCheckHost := spec.NormalizeHost(rs.WorkVpnCheckHost)
	if workCheckHost != "" && !spec.IsValidHostOrIP(workCheckHost) {
		workCheckHost = ""
	}
	if workCheckHost == "" && s != nil {
		workCheckHost = spec.NormalizeHost(s.WorkVpnCheckHostDefault)
	}

	subURL := ""
	if !isTemplate {
		candSub := strings.TrimSpace(rs.SubUrl)
		if (strings.HasPrefix(candSub, "http://") || strings.HasPrefix(candSub, "https://")) && !strings.ContainsAny(candSub, " \t\r\n") {
			subURL = candSub
		}
	}

	workEnabled := boolOr(rs.WorkVpnEnabled, false)
	workAutoHost := boolOr(rs.WorkVpnAutoHost, len(workPool) > 1)

	aiDed := boolOr(rs.AiDedicatedEnabled, boolOr(rs.AiSeparateNode, false))
	aiKs := boolOr(rs.AiKillswitchEnabled, boolOr(rs.AiKillSwitch, false))
	adsBlock := boolOr(rs.AdsBlockEnabled, boolOr(rs.BlockAds, false))
	globalVpn := boolOr(rs.GlobalVpnMode, strings.EqualFold(strings.TrimSpace(rs.Mode), "global"))

	rawAiNode := strings.TrimSpace(rs.AiNode)
	if rawAiNode == "" {
		rawAiNode = strings.TrimSpace(rs.AiSelectedNode)
	}
	safeAiNode := ""
	if !isTemplate && rawAiNode != "" && !strings.Contains(rawAiNode, "://") {
		safeAiNode = rawAiNode
	}

	safeServices := make(map[string]AiServiceConfig, len(s.AiServices))
	for _, svc := range s.AiServices {
		rawCfg, hasCfg := rs.AiServices[svc.ID]
		ksVal := aiKs
		if hasCfg && rawCfg.KillSwitch != nil {
			ksVal = *rawCfg.KillSwitch
		} else if ksMapVal, ok := rs.AiServiceKillSwitch[svc.ID]; ok {
			ksVal = ksMapVal
		}

		if isTemplate {
			safeServices[svc.ID] = AiServiceConfig{
				Auto:         true,
				Node:         "",
				HasSavedLink: false,
				KillSwitch:   ksVal,
			}
			continue
		}

		nodeVal := strings.TrimSpace(rawCfg.Node)
		autoVal := true
		if hasCfg {
			autoVal = boolOr(rawCfg.Auto, true)
		}
		if nodeVal == "" {
			if mapped := strings.TrimSpace(rs.AiServiceNodes[svc.ID]); mapped != "" && !strings.EqualFold(mapped, "auto") {
				nodeVal = mapped
				autoVal = false
			}
		}
		isURI := strings.Contains(nodeVal, "://")
		hasSaved := isURI || (hasCfg && boolOr(rawCfg.HasSavedLink, false))
		if isURI {
			nodeVal = ""
		}
		safeServices[svc.ID] = AiServiceConfig{
			Auto:         autoVal,
			Node:         nodeVal,
			HasSavedLink: hasSaved,
			KillSwitch:   ksVal,
		}
	}

	exportedAt := strings.TrimSpace(env.ExportedAt)
	if exportedAt == "" {
		exportedAt = time.Now().UTC().Format(time.RFC3339)
	}
	appVer := "1.3"
	if s != nil && s.AppVersion != "" {
		appVer = s.AppVersion
	}

	return &Profile{
		FormatVersion: 1,
		AppVersion:    appVer,
		ExportedAt:    exportedAt,
		IsTemplate:    isTemplate,
		Settings: SafeSettings{
			SubUrl:              subURL,
			WorkVpnEnabled:      workEnabled,
			WorkVpnAutoHost:     workAutoHost,
			WorkVpnHost:         workHost,
			WorkVpnPool:         workPool,
			WorkVpnSubnet:       workSubnet,
			WorkVpnCheckHost:    workCheckHost,
			AiDedicatedEnabled:  aiDed,
			AiNode:              safeAiNode,
			AiServices:          safeServices,
			AiKillswitchEnabled: aiKs,
			TrayEnabled:         boolOr(rs.TrayEnabled, true),
			AdsBlockEnabled:     adsBlock,
			StrictRoute:         boolOr(rs.StrictRoute, true),
			IncludeNodeRegex:    strings.TrimSpace(rs.IncludeNodeRegex),
			ExcludeNodeRegex:    strings.TrimSpace(rs.ExcludeNodeRegex),
			GlobalVpnMode:       globalVpn,
		},
		Lists: Lists{
			Direct: normalizeDomainSlice(rl.Direct, rl.DirectDomains),
			VPN:    normalizeDomainSlice(rl.VPN, rl.VpnDomains),
			Work:   normalizeDomainSlice(rl.Work, rl.WorkDomains),
			AI:     normalizeDomainSlice(rl.AI, rl.AiDomains),
			Apps:   normalizeAppSlice(rl.Apps, rl.DirectApps),
		},
	}, nil
}
