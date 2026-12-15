package nodes

import (
	"encoding/json"
	"fmt"
	"sort"
	"strings"

	"chroxy-core/internal/spec"
)

// ProxyNodeItem is a display-ready selector option for macOS and Windows UIs.
type ProxyNodeItem struct {
	Tag     string `json:"tag"`
	Label   string `json:"label"`
	DelayMs *int   `json:"delay_ms,omitempty"`
}

// AiSelectorGroup describes a per-service AI Clash selector group.
type AiSelectorGroup struct {
	ID        string          `json:"id"`
	Label     string          `json:"label"`
	GroupTag  string          `json:"group_tag"`
	ActiveTag string          `json:"active_tag"`
	Nodes     []ProxyNodeItem `json:"nodes"`
}

// ClashGroupsResult is the unified JSON output of `chroxy-core clash-groups`.
type ClashGroupsResult struct {
	NodeDesc            string            `json:"node_desc"`
	ActiveVpnTag        string            `json:"active_vpn_tag"`
	VpnAutoNow          string            `json:"vpn_auto_now"`
	VpnNodes            []ProxyNodeItem   `json:"vpn_nodes"`
	ActiveAiTag         string            `json:"active_ai_tag"`
	AiNodes             []ProxyNodeItem   `json:"ai_nodes"`
	AiGroups            []AiSelectorGroup `json:"ai_groups"`
	CustomAiActiveParts []string          `json:"custom_ai_active_parts"`
	AiStatusSummary     []string          `json:"ai_status_summary"`
}

func lastPositiveDelay(proxies map[string]clashProxyItem, tag string) (int, bool) {
	item, ok := proxies[tag]
	if !ok || len(item.History) == 0 {
		return 0, false
	}
	d := item.History[len(item.History)-1].Delay
	if d <= 0 {
		return 0, false
	}
	return d, true
}

func formatNodeWithDelay(proxies map[string]clashProxyItem, tag string) (ProxyNodeItem, int) {
	const unmeasured = 999999
	if d, ok := lastPositiveDelay(proxies, tag); ok {
		dv := d
		return ProxyNodeItem{
			Tag:     tag,
			Label:   fmt.Sprintf("%s · %d мс", tag, d),
			DelayMs: &dv,
		}, d
	}
	return ProxyNodeItem{Tag: tag, Label: tag}, unmeasured
}

type sortableNodeItem struct {
	item  ProxyNodeItem
	delay int
}

func sortNodeItems(items []sortableNodeItem) []ProxyNodeItem {
	sort.Slice(items, func(i, j int) bool {
		if items[i].delay != items[j].delay {
			return items[i].delay < items[j].delay
		}
		return items[i].item.Tag < items[j].item.Tag
	})
	out := make([]ProxyNodeItem, len(items))
	for i, it := range items {
		out[i] = it.item
	}
	return out
}

// ParseClashGroupsJSON parses a Clash API `/proxies` JSON payload into
// UI-ready VPN, legacy AI, and per-service AI selector groups.
func ParseClashGroupsJSON(s *spec.Spec, rawJSON []byte) (*ClashGroupsResult, error) {
	res := &ClashGroupsResult{
		VpnNodes:            []ProxyNodeItem{},
		AiNodes:             []ProxyNodeItem{},
		AiGroups:            []AiSelectorGroup{},
		CustomAiActiveParts: []string{},
		AiStatusSummary:     []string{},
	}
	trimmed := strings.TrimSpace(string(rawJSON))
	if trimmed == "" {
		return res, nil
	}

	var env filterEnvelope
	if err := json.Unmarshal([]byte(trimmed), &env); err != nil {
		return nil, fmt.Errorf("некорректный JSON Clash /proxies: %w", err)
	}
	if env.Proxies == nil {
		return nil, fmt.Errorf("в ответе Clash /proxies отсутствует объект proxies")
	}
	if len(env.Proxies) == 0 {
		return res, nil
	}
	proxies := env.Proxies

	vpnObj := proxies["VPN"]
	autoObj := proxies["VPN-auto"]
	res.ActiveVpnTag = strings.TrimSpace(vpnObj.Now)
	res.VpnAutoNow = strings.TrimSpace(autoObj.Now)

	displayNow := res.ActiveVpnTag
	if res.ActiveVpnTag == "VPN-auto" && res.VpnAutoNow != "" {
		displayNow = res.VpnAutoNow
	}
	delayNote := ""
	if res.ActiveVpnTag != "" && res.ActiveVpnTag != "VPN-auto" {
		if d, ok := lastPositiveDelay(proxies, res.ActiveVpnTag); ok {
			delayNote = fmt.Sprintf(" · %d мс", d)
		}
	} else if d, ok := lastPositiveDelay(proxies, "VPN-auto"); ok {
		delayNote = fmt.Sprintf(" · %d мс", d)
	} else if res.VpnAutoNow != "" {
		if d, ok := lastPositiveDelay(proxies, res.VpnAutoNow); ok {
			delayNote = fmt.Sprintf(" · %d мс", d)
		}
	}
	if displayNow != "" {
		res.NodeDesc = displayNow + delayNote
	}

	// Main VPN selector nodes
	if len(vpnObj.All) > 0 {
		var autoItems []ProxyNodeItem
		var sortable []sortableNodeItem
		for _, t := range vpnObj.All {
			if t == "VPN-auto" {
				lbl := "Автовыбор (быстрый)"
				if res.VpnAutoNow != "" {
					lbl = "Автовыбор (быстрый) — " + res.VpnAutoNow
				}
				autoItems = append(autoItems, ProxyNodeItem{Tag: t, Label: lbl})
				continue
			}
			item, d := formatNodeWithDelay(proxies, t)
			sortable = append(sortable, sortableNodeItem{item: item, delay: d})
		}
		res.VpnNodes = append(autoItems, sortNodeItems(sortable)...)
	}

	// Legacy AI selector group
	if aiObj, ok := proxies["AI"]; ok {
		res.ActiveAiTag = strings.TrimSpace(aiObj.Now)
		if len(aiObj.All) > 0 {
			var pinned []ProxyNodeItem
			var sortable []sortableNodeItem
			for _, t := range aiObj.All {
				item, d := formatNodeWithDelay(proxies, t)
				if strings.HasPrefix(t, "AI: ") {
					pinned = append(pinned, item)
				} else {
					sortable = append(sortable, sortableNodeItem{item: item, delay: d})
				}
			}
			res.AiNodes = append(pinned, sortNodeItems(sortable)...)
		}
	}

	// Per-service AI selector groups
	autoGeminiNow := strings.TrimSpace(proxies["AI-GEMINI-auto"].Now)
	if s != nil {
		for _, svc := range s.AiServices {
			svcObj, exists := proxies[svc.SelectorTag]
			if !exists {
				continue
			}
			nowTag := strings.TrimSpace(svcObj.Now)
			if nowTag == "" {
				continue
			}
			if nowTag == "AI-GEMINI-auto" {
				if autoGeminiNow == "" {
					res.AiStatusSummary = append(res.AiStatusSummary, fmt.Sprintf("%s: авто (США/UK)", svc.Label))
				} else {
					res.AiStatusSummary = append(res.AiStatusSummary, fmt.Sprintf("%s: авто (%s)", svc.Label, autoGeminiNow))
				}
			} else {
				res.AiStatusSummary = append(res.AiStatusSummary, fmt.Sprintf("%s: %s", svc.Label, nowTag))
			}
			if nowTag != "AI-GEMINI-auto" && nowTag != "VPN-auto" {
				res.CustomAiActiveParts = append(res.CustomAiActiveParts, fmt.Sprintf("%s: %s", svc.Label, nowTag))
			}
			if len(svcObj.All) == 0 {
				continue
			}

			var pinnedAuto []ProxyNodeItem
			var pinnedLink []ProxyNodeItem
			var sortable []sortableNodeItem
			for _, t := range svcObj.All {
				if t == "AI-GEMINI-auto" {
					lbl := "Автовыбор (США/UK)"
					if autoGeminiNow != "" {
						lbl = "Автовыбор (США/UK) — " + autoGeminiNow
					}
					pinnedAuto = append(pinnedAuto, ProxyNodeItem{Tag: t, Label: lbl})
					continue
				}
				if t == "VPN-auto" {
					lbl := "Автовыбор (быстрый)"
					if res.VpnAutoNow != "" {
						lbl = "Автовыбор (быстрый) — " + res.VpnAutoNow
					}
					pinnedAuto = append(pinnedAuto, ProxyNodeItem{Tag: t, Label: lbl})
					continue
				}
				item, d := formatNodeWithDelay(proxies, t)
				if strings.HasPrefix(t, "AI ") || strings.HasPrefix(t, "AI: ") {
					pinnedLink = append(pinnedLink, item)
				} else {
					sortable = append(sortable, sortableNodeItem{item: item, delay: d})
				}
			}
			items := make([]ProxyNodeItem, 0, len(pinnedAuto)+len(pinnedLink)+len(sortable))
			items = append(items, pinnedAuto...)
			items = append(items, pinnedLink...)
			items = append(items, sortNodeItems(sortable)...)
			res.AiGroups = append(res.AiGroups, AiSelectorGroup{
				ID:        svc.ID,
				Label:     svc.Label,
				GroupTag:  svc.SelectorTag,
				ActiveTag: nowTag,
				Nodes:     items,
			})
		}
	}

	return res, nil
}
