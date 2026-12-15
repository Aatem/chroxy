package profile_test

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"chroxy-core/internal/profile"
	"chroxy-core/internal/spec"
)

func loadTestSpec(t *testing.T) *spec.Spec {
	t.Helper()
	raw, err := os.ReadFile(filepath.Join("..", "..", "spec.json"))
	if err != nil {
		t.Fatalf("read spec.json: %v", err)
	}
	s, err := spec.Load(raw)
	if err != nil {
		t.Fatalf("load spec.json: %v", err)
	}
	return s
}

func TestNormalizeStripsSecretsAndNormalizesLists(t *testing.T) {
	s := loadTestSpec(t)
	raw := []byte(`{
		"settings": {
			"mode": "global",
			"work_vpn_enabled": true,
			"work_vpn_host": "https://VPN2.example.com/test",
			"work_vpn_pool": ["vpn1.example.com", "vpn2.example.com"],
			"work_vpn_subnet": "10.20.0.0/16",
			"work_vpn_check_host": "intranet.example.com",
			"ai_separate_node": true,
			"ai_selected_node": "vless://secret-uuid@node.example.net:443#Private",
			"ai_service_nodes": {
				"claude": "vless://another-secret@claude.example.net:443#C1",
				"chatgpt": "🇳🇱 NL-1"
			},
			"ai_service_kill_switch": {"claude": true},
			"block_ads": true
		},
		"lists": {
			"direct_domains": ["https://Gosuslugi.RU/login # comment", "gosuslugi.ru", "203.0.113.5"],
			"vpn": ["Example.ORG"],
			"direct_apps": ["\"Telegram\" # chat", "telegram", "  "]
		}
	}`)

	p, err := profile.Normalize(s, raw, false)
	if err != nil {
		t.Fatalf("Normalize: %v", err)
	}
	if !p.Settings.GlobalVpnMode || !p.Settings.AdsBlockEnabled || !p.Settings.AiDedicatedEnabled {
		t.Fatalf("unexpected bool flags: %+v", p.Settings)
	}
	if p.Settings.WorkVpnHost != "vpn2.example.com" || p.Settings.WorkVpnSubnet != "10.20.0.0/16" || p.Settings.WorkVpnCheckHost != "intranet.example.com" || len(p.Settings.WorkVpnPool) != 2 {
		t.Fatalf("unexpected work vpn settings: %+v", p.Settings)
	}
	// Secret URI in ai_node must be stripped
	if p.Settings.AiNode != "" {
		t.Fatalf("expected secret URI stripped from AiNode, got %q", p.Settings.AiNode)
	}
	// Secret URI in claude service must be stripped and HasSavedLink=true
	claude := p.Settings.AiServices["claude"]
	if claude.Node != "" || !claude.HasSavedLink || !claude.KillSwitch {
		t.Fatalf("unexpected claude service: %+v", claude)
	}
	// Non-URI node name in chatgpt must be preserved
	chatgpt := p.Settings.AiServices["chatgpt"]
	if chatgpt.Node != "🇳🇱 NL-1" || chatgpt.Auto || chatgpt.HasSavedLink {
		t.Fatalf("unexpected chatgpt service: %+v", chatgpt)
	}
	if len(p.Lists.Direct) != 1 || p.Lists.Direct[0] != "gosuslugi.ru" {
		t.Fatalf("unexpected direct list: %+v", p.Lists.Direct)
	}
	if len(p.Lists.Apps) != 1 || !strings.EqualFold(p.Lists.Apps[0], "Telegram") {
		t.Fatalf("unexpected apps list: %+v", p.Lists.Apps)
	}
}

func TestNormalizeTemplateResetsPerServiceNodes(t *testing.T) {
	s := loadTestSpec(t)
	raw := []byte(`{
		"ai_node": "🇳🇱 NL-1",
		"ai_services": {
			"claude": {"auto": false, "node": "🇩🇪 DE-1", "killswitch": true}
		}
	}`)

	p, err := profile.Normalize(s, raw, true)
	if err != nil {
		t.Fatalf("Normalize template: %v", err)
	}
	if !p.IsTemplate {
		t.Fatalf("expected IsTemplate=true")
	}
	if p.Settings.WorkVpnEnabled {
		t.Fatalf("template without work_vpn_enabled should default to false")
	}
	if len(p.Settings.WorkVpnPool) != 0 {
		t.Fatalf("expected empty WorkVpnPool slice, got %v", p.Settings.WorkVpnPool)
	}
	if p.Settings.AiNode != "" {
		t.Fatalf("template should clear AiNode, got %q", p.Settings.AiNode)
	}
	claude := p.Settings.AiServices["claude"]
	if !claude.Auto || claude.Node != "" || claude.HasSavedLink || !claude.KillSwitch {
		t.Fatalf("template claude service unexpected: %+v", claude)
	}
}

func TestNormalizeErrors(t *testing.T) {
	s := loadTestSpec(t)
	if _, err := profile.Normalize(s, []byte("  "), false); err == nil {
		t.Fatalf("expected error on empty JSON")
	}
	if _, err := profile.Normalize(s, []byte("{bad"), false); err == nil {
		t.Fatalf("expected error on malformed JSON")
	}
}
