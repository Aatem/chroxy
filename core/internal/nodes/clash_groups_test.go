package nodes

import (
	"testing"

	"chroxy-core/internal/spec"
)

func TestParseClashGroupsJSON(t *testing.T) {
	s := mustLoadSpecForTest(t)
	payload := `{
		"proxies": {
			"VPN": {
				"now": "VPN-auto",
				"all": ["VPN-auto", "🇩🇪 DE-1", "🇳🇱 NL-1", "🇺🇸 US-1"]
			},
			"VPN-auto": {
				"now": "🇳🇱 NL-1",
				"history": [{"delay": 42}]
			},
			"AI": {
				"now": "AI: Dedicated",
				"all": ["🇺🇸 US-1", "AI: Dedicated", "🇳🇱 NL-1"]
			},
			"AI-GEMINI": {
				"now": "AI-GEMINI-auto",
				"all": ["AI-GEMINI-auto", "🇺🇸 US-1", "AI Gemini Custom", "🇳🇱 NL-1"]
			},
			"AI-GEMINI-auto": {
				"now": "🇺🇸 US-1"
			},
			"AI-CLAUDE": {
				"now": "🇳🇱 NL-1",
				"all": ["VPN-auto", "🇳🇱 NL-1", "🇩🇪 DE-1"]
			},
			"🇩🇪 DE-1": {"history": [{"delay": 60}]},
			"🇳🇱 NL-1": {"history": [{"delay": 40}]},
			"🇺🇸 US-1": {"history": [{"delay": 120}]}
		}
	}`

	res, err := ParseClashGroupsJSON(s, []byte(payload))
	if err != nil {
		t.Fatalf("ParseClashGroupsJSON failed: %v", err)
	}
	if res.NodeDesc != "🇳🇱 NL-1 · 42 мс" {
		t.Errorf("node_desc = %q, want '🇳🇱 NL-1 · 42 мс'", res.NodeDesc)
	}
	if res.ActiveVpnTag != "VPN-auto" || res.VpnAutoNow != "🇳🇱 NL-1" {
		t.Errorf("unexpected vpn tags: active=%q autoNow=%q", res.ActiveVpnTag, res.VpnAutoNow)
	}
	if len(res.VpnNodes) != 4 || res.VpnNodes[0].Tag != "VPN-auto" || res.VpnNodes[1].Tag != "🇳🇱 NL-1" {
		t.Fatalf("unexpected vpn_nodes order: %+v", res.VpnNodes)
	}
	if res.ActiveAiTag != "AI: Dedicated" || len(res.AiNodes) != 3 || res.AiNodes[0].Tag != "AI: Dedicated" {
		t.Fatalf("unexpected legacy AI group: active=%q nodes=%+v", res.ActiveAiTag, res.AiNodes)
	}
	if len(res.AiGroups) != 2 {
		t.Fatalf("expected 2 per-service AI groups (claude + gemini), got %d", len(res.AiGroups))
	}
	if res.AiGroups[0].ID != "claude" || res.AiGroups[0].ActiveTag != "🇳🇱 NL-1" {
		t.Errorf("unexpected claude group: %+v", res.AiGroups[0])
	}
	if res.AiGroups[1].ID != "gemini" || res.AiGroups[1].Nodes[0].Tag != "AI-GEMINI-auto" || res.AiGroups[1].Nodes[1].Tag != "AI Gemini Custom" {
		t.Errorf("unexpected gemini group ordering: %+v", res.AiGroups[1])
	}
	if len(res.CustomAiActiveParts) != 1 || res.CustomAiActiveParts[0] != "Claude: 🇳🇱 NL-1" {
		t.Errorf("unexpected custom_ai_active_parts: %+v", res.CustomAiActiveParts)
	}
	if len(res.AiStatusSummary) != 2 {
		t.Errorf("unexpected ai_status_summary: %+v", res.AiStatusSummary)
	}
}

func TestParseClashGroupsManualVpnAndErrors(t *testing.T) {
	s := mustLoadSpecForTest(t)

	// Manual VPN node selected while VPN-auto points to a faster node; legacy AI present without per-service groups.
	manualPayload := `{
		"proxies": {
			"VPN": {"now": "DE-Manual", "all": ["VPN-auto", "DE-Manual", "NL-Fast"]},
			"VPN-auto": {"now": "NL-Fast", "history": [{"delay": 25}]},
			"DE-Manual": {"history": [{"delay": 95}]},
			"NL-Fast": {"history": [{"delay": 25}]},
			"AI": {"now": "AI: Legacy", "all": ["AI: Legacy", "NL-Fast"]}
		}
	}`
	res, err := ParseClashGroupsJSON(s, []byte(manualPayload))
	if err != nil {
		t.Fatalf("ParseClashGroupsJSON(manual) failed: %v", err)
	}
	if res.NodeDesc != "DE-Manual · 95 мс" {
		t.Errorf("node_desc = %q, want 'DE-Manual · 95 мс'", res.NodeDesc)
	}
	if len(res.VpnNodes) == 0 || res.VpnNodes[0].Label != "Автовыбор (быстрый) — NL-Fast" {
		t.Errorf("VPN-auto label = %q, want 'Автовыбор (быстрый) — NL-Fast'", res.VpnNodes[0].Label)
	}
	if res.ActiveAiTag != "AI: Legacy" {
		t.Errorf("active_ai_tag = %q, want 'AI: Legacy'", res.ActiveAiTag)
	}
	if len(res.AiStatusSummary) != 0 {
		t.Errorf("ai_status_summary should exclude legacy AI fallback, got %+v", res.AiStatusSummary)
	}

	// Unauthorized / missing proxies object must return an error so callers mark Clash API unavailable.
	if _, err := ParseClashGroupsJSON(s, []byte(`{"message":"unauthorized"}`)); err == nil {
		t.Errorf("expected error for payload without proxies field")
	}
}

func mustLoadSpecForTest(t *testing.T) *spec.Spec {
	t.Helper()
	raw := `{
		"app_name": "Chroxy",
		"app_version": "1.2",
		"sing_box_version": "1.14.12",
		"reserved_outbound_tags": ["direct-out", "VPN", "VPN-auto"],
		"ai_services": [
			{"id": "claude", "label": "Claude", "selector_tag": "AI-CLAUDE"},
			{"id": "gemini", "label": "Gemini / Antigravity", "selector_tag": "AI-GEMINI"}
		]
	}`
	s, err := spec.Load([]byte(raw))
	if err != nil {
		t.Fatalf("spec.Load: %v", err)
	}
	return s
}
