package config_test

import (
	"context"
	"os"
	"path/filepath"
	"testing"

	"chroxy-core/internal/config"
	"chroxy-core/internal/spec"
	"chroxy-core/internal/subparse"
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

func boolPtr(v bool) *bool { return &v }

func sampleOutbounds() []subparse.Outbound {
	return []subparse.Outbound{
		{"type": "vless", "tag": "🇺🇸 US-1", "server": "us1.example.net", "server_port": 443, "uuid": "11111111-1111-1111-1111-111111111111"},
		{"type": "vless", "tag": "🇳🇱 NL-1", "server": "nl1.example.net", "server_port": 443, "uuid": "22222222-2222-2222-2222-222222222222"},
		{"type": "vless", "tag": "🇷🇺 RU-1", "server": "ru1.example.net", "server_port": 443, "uuid": "33333333-3333-3333-3333-333333333333"},
	}
}

func TestBuildSmartAndGlobalModes(t *testing.T) {
	s := loadTestSpec(t)

	smartOut, err := config.Build(context.Background(), s, config.BuildRequest{
		Platform:       "macos",
		Outbounds:      sampleOutbounds(),
		Settings:       config.Settings{Mode: "smart", BlockAds: boolPtr(true)},
		Lists:          config.Lists{DirectDomains: []string{"gosuslugi.ru"}, VpnDomains: []string{"example.org"}, DirectApps: []string{"/Applications/Telegram.app", "Telegram"}},
		RulesDir:       "/tmp/rules",
		AvailableRules: []string{"ru-only", "ai", "ads", "youtube"},
	})
	if err != nil {
		t.Fatalf("Build smart failed: %v", err)
	}
	if smartOut.Summary.GlobalVpn {
		t.Fatalf("expected smart mode, got global")
	}
	if !smartOut.Summary.AdsBlock {
		t.Fatalf("expected ads block enabled")
	}
	if smartOut.Summary.DirectApps != 1 {
		t.Fatalf("expected 1 deduplicated direct app, got %d", smartOut.Summary.DirectApps)
	}
	routeObj := smartOut.Config["route"].(map[string]any)
	if routeObj["final"] != "direct-out" {
		t.Fatalf("smart mode final = %v, want direct-out", routeObj["final"])
	}

	globalOut, err := config.Build(context.Background(), s, config.BuildRequest{
		Platform:       "windows",
		Outbounds:      sampleOutbounds(),
		Settings:       config.Settings{GlobalVpnMode: boolPtr(true), AiKillswitchEnabled: boolPtr(true)},
		Lists:          config.Lists{DirectApps: []string{`C:\Windows\System32\mstsc.exe`, "MSTSC.EXE"}},
		AvailableRules: []string{"ru-only", "ai", "ads", "youtube"},
	})
	if err != nil {
		t.Fatalf("Build global failed: %v", err)
	}
	if !globalOut.Summary.GlobalVpn || !globalOut.Summary.AiKillSwitch {
		t.Fatalf("unexpected global summary: %+v", globalOut.Summary)
	}
	if globalOut.Summary.DirectApps != 1 {
		t.Fatalf("expected 1 deduplicated windows app, got %d", globalOut.Summary.DirectApps)
	}
	inbounds := globalOut.Config["inbounds"].([]map[string]any)
	if len(inbounds) != 2 || inbounds[1]["tag"] != "ai-dns-in" {
		t.Fatalf("expected ai-dns-in inbound when killswitch enabled, got %+v", inbounds)
	}
	winRoute := globalOut.Config["route"].(map[string]any)
	if winRoute["final"] != "VPN" {
		t.Fatalf("global mode final = %v, want VPN", winRoute["final"])
	}
}

func TestBuildPerServiceAndCustomURI(t *testing.T) {
	s := loadTestSpec(t)

	customURI := "vless://44444444-4444-4444-4444-444444444444@ai.example.net:443?security=tls&sni=ai.example.net#MyCustomAI"
	out, err := config.Build(context.Background(), s, config.BuildRequest{
		Platform:  "macos",
		Outbounds: sampleOutbounds(),
		Settings: config.Settings{
			AiDedicatedEnabled: boolPtr(true),
			AiServices: map[string]config.AiServiceSetting{
				"claude": {Auto: boolPtr(false), Node: customURI, KillSwitch: boolPtr(true)},
				"gemini": {Auto: boolPtr(true)},
			},
		},
	})
	if err != nil {
		t.Fatalf("Build per-service custom URI failed: %v", err)
	}
	if !out.Summary.AiKillSwitch {
		t.Fatalf("expected effective AiKillSwitch=true when claude has killswitch=true")
	}

	// Verify AI-GEMINI-auto urltest was created for US node
	foundGeminiAuto := false
	foundCustomClaude := false
	for _, raw := range out.Config["outbounds"].([]any) {
		m, ok := raw.(map[string]any)
		if !ok {
			if ob, ok2 := raw.(subparse.Outbound); ok2 {
				m = map[string]any(ob)
			}
		}
		if m["tag"] == "AI-GEMINI-auto" {
			foundGeminiAuto = true
		}
		if m["tag"] == "AI Claude: MyCustomAI" {
			foundCustomClaude = true
		}
	}
	if !foundGeminiAuto {
		t.Fatalf("expected AI-GEMINI-auto urltest outbound")
	}
	if !foundCustomClaude {
		t.Fatalf("expected custom Claude URI outbound")
	}
}

func TestBuildErrors(t *testing.T) {
	s := loadTestSpec(t)

	if _, err := config.Build(context.Background(), s, config.BuildRequest{Platform: "macos"}); err == nil {
		t.Fatalf("expected error on empty outbounds/subscription")
	}

	_, err := config.Build(context.Background(), s, config.BuildRequest{
		Platform:  "macos",
		Outbounds: sampleOutbounds(),
		Settings: config.Settings{
			AiDedicatedEnabled: boolPtr(true),
			AiServices: map[string]config.AiServiceSetting{
				"claude": {Auto: boolPtr(false), Node: ""},
			},
		},
	})
	if err == nil {
		t.Fatalf("expected error when manual AI node is empty")
	}

	_, err = config.Build(context.Background(), s, config.BuildRequest{
		Platform:  "macos",
		Outbounds: sampleOutbounds(),
		Settings: config.Settings{
			AiDedicatedEnabled: boolPtr(true),
			AiServiceNodes:     map[string]string{"chatgpt": "NonExistentCountryZZZ"},
		},
	})
	if err == nil {
		t.Fatalf("expected error when AI node selector matches nothing")
	}
}

func TestSettingsHelperMethods(t *testing.T) {
	s := loadTestSpec(t)
	st := &config.Settings{
		WorkVpnHost:      "  https://vpn2.example.com/path  ",
		WorkVpnPool:      []string{"vpn1.example.com", "vpn2.example.com"},
		WorkVpnSubnet:    "10.20.0.0/16",
		WorkVpnCheckHost: "https://intranet.example.com/app",
	}
	if got := st.EffectiveWorkHost(s); got != "vpn2.example.com" {
		t.Fatalf("EffectiveWorkHost = %q", got)
	}
	if got := st.EffectiveWorkSubnet(s); got != "10.20.0.0/16" {
		t.Fatalf("EffectiveWorkSubnet = %q", got)
	}
	if got := st.EffectiveWorkCheckHost(s); got != "intranet.example.com" {
		t.Fatalf("EffectiveWorkCheckHost = %q", got)
	}
	if pool := st.EffectiveWorkPool(s); len(pool) != 2 {
		t.Fatalf("EffectiveWorkPool = %v", pool)
	}
	empty := &config.Settings{}
	if got := empty.EffectiveWorkHost(s); got != "" {
		t.Fatalf("default EffectiveWorkHost = %q, want empty", got)
	}
}
