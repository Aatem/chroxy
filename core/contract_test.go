package main

import (
	"bytes"
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"strings"
	"testing"

	"chroxy-core/internal/config"
	"chroxy-core/internal/humanize"
	"chroxy-core/internal/nodes"
	"chroxy-core/internal/profile"
	"chroxy-core/internal/route"
	"chroxy-core/internal/subparse"
)

func fixturesDir(t *testing.T) string {
	t.Helper()
	p := filepath.Join("..", "shared", "tests")
	if _, err := os.Stat(p); err != nil {
		t.Fatalf("fixtures dir %s not found: %v", p, err)
	}
	return p
}

func findSingBox(t *testing.T) string {
	t.Helper()
	var candidates []string
	if envBin := strings.TrimSpace(os.Getenv("CHROXY_SING_BOX_BIN")); envBin != "" {
		candidates = append(candidates, envBin)
	}
	if home, err := os.UserHomeDir(); err == nil && home != "" {
		candidates = append(candidates, filepath.Join(home, "Library", "Caches", "chroxy-build", "mac", "sing-box-1.14.12-macos13-arm64", "sing-box"))
	}
	candidates = append(candidates, "/opt/homebrew/opt/sing-box/bin/sing-box")
	if lp, err := exec.LookPath("sing-box"); err == nil {
		candidates = append(candidates, lp)
	}
	for _, c := range candidates {
		if fi, err := os.Stat(c); err == nil && !fi.IsDir() {
			return c
		}
	}
	return ""
}

func runCLI(t *testing.T, stdinData string, args ...string) (int, string, string) {
	t.Helper()
	var outBuf, errBuf bytes.Buffer
	in := strings.NewReader(stdinData)
	code := run(args, in, &outBuf, &errBuf)
	return code, outBuf.String(), errBuf.String()
}

func TestCLIVersion(t *testing.T) {
	code, out, errOut := runCLI(t, "", "version")
	if code != 0 {
		t.Fatalf("version failed (code=%d): %s", code, errOut)
	}
	var got map[string]string
	if err := json.Unmarshal([]byte(out), &got); err != nil {
		t.Fatalf("invalid json: %v\n%s", err, out)
	}
	if got["app_name"] != "Chroxy" || got["app_version"] != "1.3" || got["sing_box_version"] != "1.14.12" {
		t.Fatalf("unexpected version payload: %+v", got)
	}
}

func assertSubFixtureMatchesGolden(t *testing.T, fixtureFile, expectedFile string) subparse.Result {
	t.Helper()
	dir := fixturesDir(t)
	code, out, errOut := runCLI(t, "", "parse-sub", "--file", filepath.Join(dir, fixtureFile))
	if code != 0 {
		t.Fatalf("parse-sub %s failed (code=%d): %s", fixtureFile, code, errOut)
	}

	var got subparse.Result
	if err := json.Unmarshal([]byte(out), &got); err != nil {
		t.Fatalf("unmarshal parse-sub output: %v\n%s", err, out)
	}

	rawExp, err := os.ReadFile(filepath.Join(dir, expectedFile))
	if err != nil {
		t.Fatalf("read %s: %v", expectedFile, err)
	}
	var exp struct {
		Format       string              `json:"format"`
		Tags         []string            `json:"tags"`
		FilteredTags []string            `json:"filtered_tags"`
		Stats        subparse.Stats      `json:"stats"`
		Outbounds    []subparse.Outbound `json:"outbounds"`
	}
	if err := json.Unmarshal(rawExp, &exp); err != nil {
		t.Fatalf("unmarshal %s: %v", expectedFile, err)
	}

	if got.Format != exp.Format {
		t.Errorf("%s format=%q, want %q", fixtureFile, got.Format, exp.Format)
	}
	if !reflect.DeepEqual(got.Tags, exp.Tags) {
		t.Errorf("%s tags mismatch:\ngot:  %#v\nwant: %#v", fixtureFile, got.Tags, exp.Tags)
	}
	if !reflect.DeepEqual(got.FilteredTags, exp.FilteredTags) {
		t.Errorf("%s filtered_tags mismatch:\ngot:  %#v\nwant: %#v", fixtureFile, got.FilteredTags, exp.FilteredTags)
	}
	if got.Stats != exp.Stats {
		t.Errorf("%s stats mismatch:\ngot:  %+v\nwant: %+v", fixtureFile, got.Stats, exp.Stats)
	}
	if !reflect.DeepEqual(got.Outbounds, exp.Outbounds) {
		gotJSON, _ := json.MarshalIndent(got.Outbounds, "", "  ")
		expJSON, _ := json.MarshalIndent(exp.Outbounds, "", "  ")
		t.Errorf("%s outbounds mismatch:\ngot:\n%s\nwant:\n%s", fixtureFile, string(gotJSON), string(expJSON))
	}
	if len(got.Warnings) == 0 {
		t.Errorf("%s expected non-empty warnings for skipped entries", fixtureFile)
	}
	return got
}

func TestParseSubGoldenFixtures(t *testing.T) {
	t.Run("sub-mixed.txt", func(t *testing.T) {
		res := assertSubFixtureMatchesGolden(t, "sub-mixed.txt", "expected-sub-mixed.json")
		// Explicitly double-check critical bug fixes:
		// 1) '+' preserved in pbk
		tls0 := res.Outbounds[0]["tls"].(map[string]any)
		reality0 := tls0["reality"].(map[string]any)
		if !strings.Contains(reality0["public_key"].(string), "+") {
			t.Fatalf("literal '+' was lost in reality public_key: %v", reality0["public_key"])
		}
		// 2) Hy2 without obfs-password must omit obfs
		if _, hasObfs := res.Outbounds[6]["obfs"]; hasObfs {
			t.Fatalf("hysteria2 with empty obfs-password must not have obfs field")
		}
	})

	t.Run("sub-clash.yaml", func(t *testing.T) {
		assertSubFixtureMatchesGolden(t, "sub-clash.yaml", "expected-sub-clash.json")
	})

	t.Run("sub-base64.txt", func(t *testing.T) {
		dir := fixturesDir(t)
		code, out, errOut := runCLI(t, "", "parse-sub", "--file", filepath.Join(dir, "sub-base64.txt"))
		if code != 0 {
			t.Fatalf("parse-sub sub-base64.txt failed: %s", errOut)
		}
		var got subparse.Result
		if err := json.Unmarshal([]byte(out), &got); err != nil {
			t.Fatalf("unmarshal base64 result: %v", err)
		}
		if got.Format != "base64" || got.Stats.Parsed != 4 || got.Stats.Filtered != 4 {
			t.Fatalf("unexpected base64 parse result: format=%s stats=%+v", got.Format, got.Stats)
		}
		// Check obfs+b64 preserved literal '+'
		hy2 := got.Outbounds[3]
		obfs := hy2["obfs"].(map[string]any)
		if obfs["password"] != "obfs+b64" {
			t.Fatalf("expected obfs password 'obfs+b64', got %v", obfs["password"])
		}
	})

	t.Run("control_chars_and_all_reserved_tags", func(t *testing.T) {
		input := strings.Join([]string{
			"vless://11111111-1111-1111-1111-111111111111@203.0.113.50:443?security=tls#AI-CLAUDE",
			"vless://22222222-2222-2222-2222-222222222222@203.0.113.51:443?security=tls#AI-CHATGPT",
			"vless://33333333-3333-3333-3333-333333333333@203.0.113.52:443?security=tls#AI-CURSOR",
			"vless://44444444-4444-4444-4444-444444444444@203.0.113.53:443?security=tls#AI-PERPLEXITY",
			"vless://55555555-5555-5555-5555-555555555555@203.0.113.54:443?security=tls#direct-out",
			"vless://66666666-6666-6666-6666-666666666666@203.0.113.55:443?security=tls#Node%00With%07Ctrl",
			"vless://77777777-7777-7777-7777-777777777777@203.0.113.56:443?security=tls#SameName",
			"vless://88888888-8888-8888-8888-888888888888@203.0.113.57:443?security=tls#SameName",
		}, "\n")
		code, out, errOut := runCLI(t, input, "parse-sub")
		if code != 0 {
			t.Fatalf("parse-sub stdin failed: %s", errOut)
		}
		var got subparse.Result
		if err := json.Unmarshal([]byte(out), &got); err != nil {
			t.Fatalf("unmarshal: %v", err)
		}
		wantTags := []string{
			"AI-CLAUDE (2)",
			"AI-CHATGPT (2)",
			"AI-CURSOR (2)",
			"AI-PERPLEXITY (2)",
			"direct-out (2)",
			"NodeWithCtrl",
			"SameName",
			"SameName (2)",
		}
		if !reflect.DeepEqual(got.Tags, wantTags) {
			t.Fatalf("tags mismatch:\ngot:  %#v\nwant: %#v", got.Tags, wantTags)
		}
	})
}

func compileDummySRS(t *testing.T, singBoxBin, rulesDir string, tag string, domains []string) string {
	t.Helper()
	srcJSON := map[string]any{
		"version": 3,
		"rules": []map[string]any{
			{"domain_suffix": domains},
		},
	}
	raw, _ := json.Marshal(srcJSON)
	jsonPath := filepath.Join(rulesDir, tag+".json")
	srsPath := filepath.Join(rulesDir, tag+".srs")
	if err := os.WriteFile(jsonPath, raw, 0o644); err != nil {
		t.Fatalf("write %s: %v", jsonPath, err)
	}
	cmd := exec.Command(singBoxBin, "rule-set", "compile", "--output", srsPath, jsonPath)
	if out, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("sing-box rule-set compile %s failed: %v\n%s", tag, err, string(out))
	}
	return srsPath
}

func TestBuildConfigAndSingBoxCheck(t *testing.T) {
	dir := fixturesDir(t)
	sbBin := findSingBox(t)
	if sbBin == "" {
		if os.Getenv("CI") != "" {
			t.Fatalf("sing-box binary not found on disk in CI")
		}
		t.Skip("sing-box binary not found on disk; skipping live sing-box check")
	}

	tmpDir := t.TempDir()
	rulesDir := filepath.Join(tmpDir, "rules")
	if err := os.MkdirAll(rulesDir, 0o755); err != nil {
		t.Fatalf("mkdir rules: %v", err)
	}
	// Compile real binary .srs rule-sets with sing-box 1.14.12
	compileDummySRS(t, sbBin, rulesDir, "ru-only", []string{"gosuslugi.ru", "nalog.ru"})
	compileDummySRS(t, sbBin, rulesDir, "ai", []string{"mistral.ai"})
	compileDummySRS(t, sbBin, rulesDir, "ru-blocked-all", []string{"blocked.example.org"})
	compileDummySRS(t, sbBin, rulesDir, "youtube", []string{"youtube.com"})
	compileDummySRS(t, sbBin, rulesDir, "ads", []string{"ads.example.org"})

	rawClashSub, err := os.ReadFile(filepath.Join(dir, "sub-clash.yaml"))
	if err != nil {
		t.Fatalf("read sub-clash.yaml: %v", err)
	}

	matrix := []struct {
		name         string
		platform     string
		settingsFile string
		wantFinal    string
		wantDnsType  string
		wantAiDnsIn  bool
		wantLegacyAI bool
		wantGeminiAu bool
	}{
		{
			name:         "macos_smart",
			platform:     "macos",
			settingsFile: "settings-smart.json",
			wantFinal:    "direct-out",
			wantDnsType:  "https",
			wantAiDnsIn:  false,
			wantLegacyAI: false,
			wantGeminiAu: true,
		},
		{
			name:         "macos_global_legacy_ai",
			platform:     "macos",
			settingsFile: "settings-global.json",
			wantFinal:    "VPN",
			wantDnsType:  "https",
			wantAiDnsIn:  false,
			wantLegacyAI: true,
			wantGeminiAu: false,
		},
		{
			name:         "windows_smart",
			platform:     "windows",
			settingsFile: "settings-smart.json",
			wantFinal:    "direct-out",
			wantDnsType:  "udp",
			wantAiDnsIn:  false,
			wantLegacyAI: false,
			wantGeminiAu: true,
		},
		{
			name:         "windows_global_legacy_ai",
			platform:     "windows",
			settingsFile: "settings-global.json",
			wantFinal:    "VPN",
			wantDnsType:  "udp",
			wantAiDnsIn:  false,
			wantLegacyAI: true,
			wantGeminiAu: false,
		},
		{
			name:         "macos_killswitch_per_service_ai",
			platform:     "macos",
			settingsFile: "settings-killswitch.json",
			wantFinal:    "direct-out",
			wantDnsType:  "https",
			wantAiDnsIn:  true,
			wantLegacyAI: false,
			wantGeminiAu: false, // gemini pinned manually in settings-killswitch.json
		},
		{
			name:         "windows_killswitch_udp",
			platform:     "windows",
			settingsFile: "settings-killswitch.json",
			wantFinal:    "direct-out",
			wantDnsType:  "udp",
			wantAiDnsIn:  true,
			wantLegacyAI: false,
			wantGeminiAu: false,
		},
	}

	for _, tc := range matrix {
		t.Run(tc.name, func(t *testing.T) {
			rawSt, err := os.ReadFile(filepath.Join(dir, tc.settingsFile))
			if err != nil {
				t.Fatalf("read %s: %v", tc.settingsFile, err)
			}
			var st config.Settings
			if err := json.Unmarshal(rawSt, &st); err != nil {
				t.Fatalf("unmarshal %s: %v", tc.settingsFile, err)
			}
			if tc.platform == "macos" && tc.name == "macos_global_legacy_ai" {
				st.DnsDirectMode = "doh"
				st.TunInterface = "utun198"
				st.ClashListen = "127.0.0.1:19090"
				st.AiDnsListen = "127.0.0.1"
				st.AiDnsUpstreamPort = 16154
			}
			if tc.platform == "windows" && tc.name == "windows_smart" {
				st.DnsDirectMode = "udp"
				st.TunInterface = "chroxy-tun"
				st.ClashListen = "127.0.0.1:9090"
			}
			if tc.platform == "windows" && tc.name == "windows_killswitch_udp" {
				st.DnsDirectMode = "udp"
				st.TunInterface = "chroxy-tun"
				st.AiDnsListen = "127.0.0.199"
				st.AiDnsUpstreamPort = 53
				st.ClashListen = "127.0.0.1:9090"
			}

			req := config.BuildRequest{
				Platform:        tc.platform,
				RawSubscription: string(rawClashSub),
				Settings:        st,
				Lists: config.Lists{
					DirectDomains: []string{"gosuslugi.ru"},
					WorkDomains:   []string{"corp.example.com"},
					VpnDomains:    []string{"custom-vpn.example.org"},
					AiDomains:     []string{"custom-ai.example.org"},
					DirectApps:    []string{"Transmission"},
				},
				RulesDir:    rulesDir,
				CacheDbPath: filepath.Join(tmpDir, tc.name+"-cache.db"),
				LogPath:     filepath.Join(tmpDir, tc.name+"-sing-box.log"),
			}
			reqBytes, _ := json.Marshal(req)
			cfgOutPath := filepath.Join(tmpDir, tc.name+"-sing-box.json")

			code, out, errOut := runCLI(t, string(reqBytes), "build-config", "--out", cfgOutPath)
			if code != 0 {
				t.Fatalf("build-config %s failed (code=%d): %s", tc.name, code, errOut)
			}
			var meta map[string]any
			if err := json.Unmarshal([]byte(out), &meta); err != nil {
				t.Fatalf("invalid build-config summary JSON: %v\n%s", err, out)
			}
			if meta["ok"] != true || meta["changed"] != true {
				t.Fatalf("unexpected build summary: %+v", meta)
			}

			// Parse generated sing-box config and inspect key invariants
			cfgBytes, err := os.ReadFile(cfgOutPath)
			if err != nil {
				t.Fatalf("read generated config: %v", err)
			}
			var cfg map[string]any
			if err := json.Unmarshal(cfgBytes, &cfg); err != nil {
				t.Fatalf("unmarshal generated config: %v", err)
			}

			routeObj := cfg["route"].(map[string]any)
			if routeObj["final"] != tc.wantFinal {
				t.Errorf("route.final = %v, want %q", routeObj["final"], tc.wantFinal)
			}

			dnsObj := cfg["dns"].(map[string]any)
			dnsServers := dnsObj["servers"].([]any)
			dnsDirect := dnsServers[0].(map[string]any)
			if dnsDirect["type"] != tc.wantDnsType {
				t.Errorf("dns-direct.type = %v, want %q", dnsDirect["type"], tc.wantDnsType)
			}

			inbounds := cfg["inbounds"].([]any)
			hasAiDnsIn := false
			for _, inb := range inbounds {
				if inb.(map[string]any)["tag"] == "ai-dns-in" {
					hasAiDnsIn = true
				}
			}
			if hasAiDnsIn != tc.wantAiDnsIn {
				t.Errorf("has ai-dns-in = %v, want %v", hasAiDnsIn, tc.wantAiDnsIn)
			}

			outbounds := cfg["outbounds"].([]any)
			obTags := map[string]map[string]any{}
			for _, ob := range outbounds {
				m := ob.(map[string]any)
				obTags[m["tag"].(string)] = m
			}
			for _, required := range []string{"direct-out", "VPN", "VPN-auto"} {
				if _, ok := obTags[required]; !ok {
					t.Errorf("missing required outbound %q", required)
				}
			}
			_, hasLegacyAI := obTags["AI"]
			if hasLegacyAI != tc.wantLegacyAI {
				t.Errorf("has legacy AI selector = %v, want %v", hasLegacyAI, tc.wantLegacyAI)
			}
			_, hasGeminiAuto := obTags["AI-GEMINI-auto"]
			if hasGeminiAuto != tc.wantGeminiAu {
				t.Errorf("has AI-GEMINI-auto = %v, want %v", hasGeminiAuto, tc.wantGeminiAu)
			}
			if !tc.wantLegacyAI {
				for _, sel := range []string{"AI-CLAUDE", "AI-CHATGPT", "AI-GEMINI", "AI-CURSOR", "AI-PERPLEXITY"} {
					if _, ok := obTags[sel]; !ok {
						t.Errorf("missing per-service AI selector %q", sel)
					}
				}
			}
			if tc.name == "macos_killswitch_per_service_ai" {
				if obTags["AI-CLAUDE"]["default"] != "🇳🇱 Нидерланды H2 YAML" {
					t.Errorf("AI-CLAUDE default = %v, want 🇳🇱 Нидерланды H2 YAML", obTags["AI-CLAUDE"]["default"])
				}
				if obTags["AI-GEMINI"]["default"] != "🇺🇸 США Reality YAML" {
					t.Errorf("AI-GEMINI default = %v, want 🇺🇸 США Reality YAML", obTags["AI-GEMINI"]["default"])
				}
			}

			// Validate with real sing-box 1.14.12 check!
			cmd := exec.Command(sbBin, "check", "-c", cfgOutPath)
			chkOut, err := cmd.CombinedOutput()
			if err != nil {
				t.Fatalf("sing-box check failed for %s: %v\n%s", tc.name, err, string(chkOut))
			}
			if strings.Contains(strings.ToLower(string(chkOut)), "deprecated") {
				t.Fatalf("sing-box check reported deprecation warning for %s:\n%s", tc.name, string(chkOut))
			}
		})
	}
}

func TestFilterTopNodes(t *testing.T) {
	clashPayload := `{
		"proxies": {
			"VPN": {
				"now": "VPN-auto",
				"all": ["VPN-auto", "AI-GEMINI", "🇷🇺 RU Moscow", "Info: 50GB left", "YouTube Fast", "🇳🇱 NL-1", "🇺🇸 US-1", "🇩🇪 DE-1", "🇫🇮 FI-1", "🇬🇧 UK-1", "🇨🇭 CH-1"]
			},
			"VPN-auto": {"now": "🇫🇮 FI-1"},
			"🇷🇺 RU Moscow": {"history": [{"delay": 5}]},
			"Info: 50GB left": {"history": [{"delay": 1}]},
			"YouTube Fast": {"history": [{"delay": 9}]},
			"🇳🇱 NL-1": {"history": [{"delay": 45}]},
			"🇺🇸 US-1": {"history": [{"delay": 110}]},
			"🇩🇪 DE-1": {"history": [{"delay": 35}]},
			"🇫🇮 FI-1": {"history": [{"delay": 25}]},
			"🇬🇧 UK-1": {"history": [{"delay": 60}]},
			"🇨🇭 CH-1": {"history": []}
		}
	}`

	code, out, errOut := runCLI(t, clashPayload, "filter-top-nodes", "--limit", "4")
	if code != 0 {
		t.Fatalf("filter-top-nodes failed: %s", errOut)
	}
	var res nodes.FilterResult
	if err := json.Unmarshal([]byte(out), &res); err != nil {
		t.Fatalf("unmarshal filter-top-nodes: %v\n%s", err, out)
	}
	if len(res.Nodes) != 4 {
		t.Fatalf("expected 4 top nodes, got %d: %+v", len(res.Nodes), res.Nodes)
	}
	wantOrder := []string{"🇫🇮 FI-1", "🇩🇪 DE-1", "🇳🇱 NL-1", "🇬🇧 UK-1"}
	for i, want := range wantOrder {
		if res.Nodes[i].Tag != want {
			t.Errorf("pos %d: got %q, want %q", i, res.Nodes[i].Tag, want)
		}
	}
	if res.ActiveLabel != "Авто · 🇫🇮 FI-1" {
		t.Errorf("active_label = %q, want 'Авто · 🇫🇮 FI-1'", res.ActiveLabel)
	}
	if res.ExcludedCount != 5 { // VPN-auto, AI-GEMINI, RU, Info, YouTube
		t.Errorf("excluded_count = %d, want 5", res.ExcludedCount)
	}
}

func TestRouteTestGoldenAndSRS(t *testing.T) {
	dir := fixturesDir(t)
	rawCases, err := os.ReadFile(filepath.Join(dir, "route-test-cases.json"))
	if err != nil {
		t.Fatalf("read route-test-cases.json: %v", err)
	}
	var suite struct {
		Settings config.Settings `json:"settings"`
		Lists    config.Lists    `json:"lists"`
		Cases    []struct {
			Name                  string `json:"name"`
			Domain                string `json:"domain"`
			Mode                  string `json:"mode"`
			ExpectedDomain        string `json:"expected_domain"`
			ExpectedKind          string `json:"expected_kind"`
			ExpectedService       string `json:"expected_service"`
			ExpectedOutbound      string `json:"expected_outbound"`
			ExpectedTitleContains string `json:"expected_title_contains"`
		} `json:"cases"`
	}
	if err := json.Unmarshal(rawCases, &suite); err != nil {
		t.Fatalf("unmarshal route-test-cases.json: %v", err)
	}

	tmpDir := t.TempDir()
	listsPath := filepath.Join(tmpDir, "lists.json")
	listsBytes, _ := json.Marshal(suite.Lists)
	_ = os.WriteFile(listsPath, listsBytes, 0o644)

	smartPath := filepath.Join(dir, "settings-smart.json")
	globalPath := filepath.Join(dir, "settings-global.json")

	for _, tc := range suite.Cases {
		t.Run(tc.Name, func(t *testing.T) {
			stPath := smartPath
			if tc.Mode == "global" {
				stPath = globalPath
			}
			// For global fixture with legacy AI node, test clean global without legacy AI so per-service cases match
			if tc.Mode == "global" {
				cleanGlobal := filepath.Join(tmpDir, "clean-global.json")
				_ = os.WriteFile(cleanGlobal, []byte(`{"mode":"global","work_vpn_enabled":true,"work_vpn_auto_host":true,"work_vpn_host":"vpn1.example.com","work_vpn_pool":["vpn1.example.com","vpn2.example.com"],"work_vpn_subnet":"10.10.0.0/16","work_vpn_check_host":"intranet.example.com"}`), 0o644)
				stPath = cleanGlobal
			}

			code, out, errOut := runCLI(t, "", "route-test",
				"--domain", tc.Domain,
				"--lists-json", listsPath,
				"--settings-json", stPath,
			)
			if code != 0 {
				t.Fatalf("route-test %s failed: %s", tc.Name, errOut)
			}
			var got route.Result
			if err := json.Unmarshal([]byte(out), &got); err != nil {
				t.Fatalf("unmarshal route-test output: %v\n%s", err, out)
			}
			if tc.ExpectedDomain != "" && got.Domain != tc.ExpectedDomain {
				t.Errorf("domain = %q, want %q", got.Domain, tc.ExpectedDomain)
			}
			if got.Kind != tc.ExpectedKind {
				t.Errorf("kind = %q, want %q (full=%+v)", got.Kind, tc.ExpectedKind, got)
			}
			if tc.ExpectedService != "" && got.Service != tc.ExpectedService {
				t.Errorf("service = %q, want %q", got.Service, tc.ExpectedService)
			}
			if tc.ExpectedOutbound != "" && got.Outbound != tc.ExpectedOutbound {
				t.Errorf("outbound = %q, want %q", got.Outbound, tc.ExpectedOutbound)
			}
			if tc.ExpectedTitleContains != "" && !strings.Contains(got.Title, tc.ExpectedTitleContains) {
				t.Errorf("title = %q, want substring %q", got.Title, tc.ExpectedTitleContains)
			}
		})
	}

	// Test real sing-box rule-set match integration
	if sbBin := findSingBox(t); sbBin != "" {
		rulesDir := filepath.Join(tmpDir, "srs")
		_ = os.MkdirAll(rulesDir, 0o755)
		compileDummySRS(t, sbBin, rulesDir, "ru-only", []string{"nalog.ru"})
		compileDummySRS(t, sbBin, rulesDir, "youtube", []string{"youtube.com"})
		compileDummySRS(t, sbBin, rulesDir, "ads", []string{"doubleclick.example.net"})

		code, out, errOut := runCLI(t, "", "route-test",
			"--domain", "www.youtube.com",
			"--settings-json", smartPath,
			"--rules-dir", rulesDir,
			"--sing-box", sbBin,
		)
		if code != 0 {
			t.Fatalf("route-test youtube.srs failed: %s", errOut)
		}
		var got route.Result
		_ = json.Unmarshal([]byte(out), &got)
		if got.Kind != "vpn" || got.Matched != "youtube.srs" {
			t.Fatalf("expected youtube.srs vpn match, got %+v", got)
		}

		code, out, _ = runCLI(t, "", "route-test",
			"--domain", "ad.doubleclick.example.net",
			"--settings-json", smartPath,
			"--rules-dir", rulesDir,
			"--sing-box", sbBin,
		)
		if code != 0 {
			t.Fatalf("route-test ads.srs failed")
		}
		_ = json.Unmarshal([]byte(out), &got)
		if got.Kind != "reject" || got.Matched != "ads.srs" {
			t.Fatalf("expected ads.srs reject match, got %+v", got)
		}
	}
}

func TestHumanizeErrorGolden(t *testing.T) {
	dir := fixturesDir(t)
	raw, err := os.ReadFile(filepath.Join(dir, "humanize-error-cases.json"))
	if err != nil {
		t.Fatalf("read humanize-error-cases.json: %v", err)
	}
	var cases []struct {
		Name            string `json:"name"`
		Input           string `json:"input"`
		ExpectedRule    string `json:"expected_rule"`
		ExpectedMessage string `json:"expected_message"`
	}
	if err := json.Unmarshal(raw, &cases); err != nil {
		t.Fatalf("unmarshal humanize-error-cases.json: %v", err)
	}
	for _, tc := range cases {
		t.Run(tc.Name, func(t *testing.T) {
			code, out, errOut := runCLI(t, "", "humanize-error", "--text", tc.Input)
			if code != 0 {
				t.Fatalf("humanize-error failed: %s", errOut)
			}
			var got humanize.Result
			if err := json.Unmarshal([]byte(out), &got); err != nil {
				t.Fatalf("unmarshal: %v", err)
			}
			if got.MatchedRule != tc.ExpectedRule {
				t.Errorf("rule = %q, want %q (msg=%q)", got.MatchedRule, tc.ExpectedRule, got.Message)
			}
			if got.Message != tc.ExpectedMessage {
				t.Errorf("message =\n  %q\nwant:\n  %q", got.Message, tc.ExpectedMessage)
			}
		})
	}

	// Verify stdin + 240-rune Cyrillic truncation
	longCyrillic := strings.Repeat("А", 260)
	code, out, errOut := runCLI(t, longCyrillic, "humanize-error")
	if code != 0 {
		t.Fatalf("humanize-error stdin failed: %s", errOut)
	}
	var trunc humanize.Result
	_ = json.Unmarshal([]byte(out), &trunc)
	if len([]rune(trunc.Message)) != 240 || !strings.HasSuffix(trunc.Message, "…") {
		t.Fatalf("expected 240-rune truncated string ending with '…', got len=%d", len([]rune(trunc.Message)))
	}
}

func TestProfileNormalizeAndTemplate(t *testing.T) {
	dirtyInput := `{
		"exported_at": "2026-01-01T00:00:00Z",
		"settings": {
			"sub_url": "https://secret-sub.example.invalid/token123",
			"clash_secret": "super-secret-token",
			"work_pass": "do-not-leak",
			"work_vpn_enabled": true,
			"work_vpn_host": "https://VPN1.EXAMPLE.COM:443/path",
			"work_vpn_pool": ["vpn1.example.com", "vpn2.example.com"],
			"work_vpn_subnet": "10.10.0.0/16",
			"work_vpn_check_host": "intranet.example.com",
			"ai_dedicated_enabled": true,
			"ai_node": "vless://secret-uuid@203.0.113.99:443#SecretNode",
			"ai_killswitch_enabled": false,
			"ai_services": {
				"claude": {"auto": false, "node": "vless://secret2@203.0.113.98:443#PrivateClaude", "killswitch": true},
				"gemini": {"auto": false, "node": "🇺🇸 US-1", "killswitch": false}
			}
		},
		"lists": {
			"direct": ["https://Gosuslugi.RU/login", ".gosuslugi.ru", "127.0.0.1"],
			"work": ["corp.example.com", "corp.example.com # dup"],
			"apps": ["\"Steam\"", "steam", "Transmission"]
		}
	}`

	// 1. Standard normalize: strips secrets, preserves non-URI node name, marks has_saved_link
	code, out, errOut := runCLI(t, dirtyInput, "profile-normalize")
	if code != 0 {
		t.Fatalf("profile-normalize failed: %s", errOut)
	}
	if !strings.Contains(out, "secret-sub.example.invalid") {
		t.Fatalf("expected valid sub_url preserved in non-template normalize, got:\n%s", out)
	}
	if strings.Contains(out, "super-secret") || strings.Contains(out, "do-not-leak") || strings.Contains(out, "secret-uuid") || strings.Contains(out, "secret2") {
		t.Fatalf("profile-normalize leaked secrets:\n%s", out)
	}
	var norm profile.Profile
	if err := json.Unmarshal([]byte(out), &norm); err != nil {
		t.Fatalf("unmarshal profile: %v", err)
	}
	if norm.IsTemplate {
		t.Errorf("expected is_template=false")
	}
	if norm.Settings.WorkVpnHost != "vpn1.example.com" || len(norm.Settings.WorkVpnPool) != 2 || norm.Settings.WorkVpnSubnet != "10.10.0.0/16" || norm.Settings.WorkVpnCheckHost != "intranet.example.com" {
		t.Errorf("unexpected work vpn settings: %+v", norm.Settings)
	}
	if norm.Settings.AiNode != "" {
		t.Errorf("expected URI ai_node stripped, got %q", norm.Settings.AiNode)
	}
	if !norm.Settings.AiServices["claude"].HasSavedLink || norm.Settings.AiServices["claude"].Node != "" || !norm.Settings.AiServices["claude"].KillSwitch {
		t.Errorf("unexpected claude service: %+v", norm.Settings.AiServices["claude"])
	}
	if norm.Settings.AiServices["gemini"].Node != "🇺🇸 US-1" || norm.Settings.AiServices["gemini"].Auto {
		t.Errorf("unexpected gemini service: %+v", norm.Settings.AiServices["gemini"])
	}
	if !reflect.DeepEqual(norm.Lists.Direct, []string{"gosuslugi.ru"}) {
		t.Errorf("unexpected direct list: %#v", norm.Lists.Direct)
	}
	if !reflect.DeepEqual(norm.Lists.Apps, []string{"Steam", "Transmission"}) {
		t.Errorf("unexpected apps list: %#v", norm.Lists.Apps)
	}

	// 2. Template mode: resets all 5 AI services to auto=true, node="", has_saved_link=false, strips sub_url
	code, outTpl, errOut := runCLI(t, dirtyInput, "profile-normalize", "--template")
	if code != 0 {
		t.Fatalf("profile-normalize --template failed: %s", errOut)
	}
	if strings.Contains(outTpl, "secret-sub") {
		t.Fatalf("profile-normalize --template leaked sub_url:\n%s", outTpl)
	}
	var tpl profile.Profile
	if err := json.Unmarshal([]byte(outTpl), &tpl); err != nil {
		t.Fatalf("unmarshal template: %v", err)
	}
	if !tpl.IsTemplate {
		t.Errorf("expected is_template=true")
	}
	if len(tpl.Settings.AiServices) != 5 {
		t.Errorf("expected all 5 ai_services in template, got %d", len(tpl.Settings.AiServices))
	}
	for id, cfg := range tpl.Settings.AiServices {
		if !cfg.Auto || cfg.Node != "" || cfg.HasSavedLink {
			t.Errorf("template service %s not reset: %+v", id, cfg)
		}
	}
	if !tpl.Settings.AiServices["claude"].KillSwitch {
		t.Errorf("template should preserve claude killswitch=true")
	}
}

func TestCLIClashGroupsSanitizeAndLoadSub(t *testing.T) {
	// 1. clash-groups
	clashIn := `{"proxies":{"VPN":{"now":"VPN-auto","all":["VPN-auto","🇳🇱 NL-1"]},"VPN-auto":{"now":"🇳🇱 NL-1","history":[{"delay":30}]},"AI-CLAUDE":{"now":"🇳🇱 NL-1","all":["VPN-auto","🇳🇱 NL-1"]},"🇳🇱 NL-1":{"history":[{"delay":30}]}}}`
	code, out, errOut := runCLI(t, clashIn, "clash-groups")
	if code != 0 {
		t.Fatalf("clash-groups failed: %s", errOut)
	}
	var cg nodes.ClashGroupsResult
	if err := json.Unmarshal([]byte(out), &cg); err != nil {
		t.Fatalf("unmarshal clash-groups: %v", err)
	}
	if cg.NodeDesc != "🇳🇱 NL-1 · 30 мс" || len(cg.AiGroups) != 1 || cg.AiGroups[0].ID != "claude" {
		t.Fatalf("unexpected clash-groups result: %+v", cg)
	}

	// 2. sanitize-diag
	code, out, errOut = runCLI(t, "Bearer abc.123 https://secret.invalid/x https://github.com/a vless://u@1.2.3.4:443#N\n", "sanitize-diag")
	if code != 0 {
		t.Fatalf("sanitize-diag failed: %s", errOut)
	}
	wantSan := "Bearer <СЕКРЕТ_СКРЫТ> <URL_СКРЫТ> https://github.com/a <URI_СКРЫТ>\n"
	if out != wantSan {
		t.Fatalf("sanitize-diag mismatch:\ngot:  %q\nwant: %q", out, wantSan)
	}

	// 3. load-sub --file
	dir := fixturesDir(t)
	code, out, errOut = runCLI(t, "", "load-sub", "--file", filepath.Join(dir, "sub-clash.yaml"), "--include-raw")
	if code != 0 {
		t.Fatalf("load-sub --file failed: %s", errOut)
	}
	var ls struct {
		Tags            []string `json:"tags"`
		RawSubscription string   `json:"raw_subscription"`
	}
	if err := json.Unmarshal([]byte(out), &ls); err != nil {
		t.Fatalf("unmarshal load-sub: %v", err)
	}
	if len(ls.Tags) == 0 || ls.RawSubscription == "" {
		t.Fatalf("unexpected load-sub output: tags=%d rawLen=%d", len(ls.Tags), len(ls.RawSubscription))
	}
}

func TestWindowsKillSwitchDisablesStrictRouteAndExcludesLoopback(t *testing.T) {
	dir := fixturesDir(t)
	rawClashSub, err := os.ReadFile(filepath.Join(dir, "sub-clash.yaml"))
	if err != nil {
		t.Fatalf("read sub-clash.yaml: %v", err)
	}
	tmpDir := t.TempDir()
	bTrue := true
	req := config.BuildRequest{
		Platform:        "windows",
		RawSubscription: string(rawClashSub),
		Settings: config.Settings{
			StrictRoute:         &bTrue,
			AiKillswitchEnabled: &bTrue,
			AiDnsListen:         "127.0.0.199",
			AiDnsUpstreamPort:   53,
		},
		RulesDir:    tmpDir,
		CacheDbPath: filepath.Join(tmpDir, "cache.db"),
		LogPath:     filepath.Join(tmpDir, "sing-box.log"),
	}
	reqBytes, _ := json.Marshal(req)
	cfgOutPath := filepath.Join(tmpDir, "win-ks.json")
	code, _, errOut := runCLI(t, string(reqBytes), "build-config", "--out", cfgOutPath)
	if code != 0 {
		t.Fatalf("build-config failed (code=%d): %s", code, errOut)
	}
	cfgBytes, err := os.ReadFile(cfgOutPath)
	if err != nil {
		t.Fatalf("read win-ks.json: %v", err)
	}
	var cfg struct {
		Inbounds []struct {
			Tag                 string   `json:"tag"`
			StrictRoute         bool     `json:"strict_route"`
			RouteExcludeAddress []string `json:"route_exclude_address"`
		} `json:"inbounds"`
	}
	if err := json.Unmarshal(cfgBytes, &cfg); err != nil {
		t.Fatalf("unmarshal win-ks.json: %v", err)
	}
	if len(cfg.Inbounds) == 0 || cfg.Inbounds[0].Tag != "tun-in" {
		t.Fatalf("expected tun-in as first inbound, got %+v", cfg.Inbounds)
	}
	tun := cfg.Inbounds[0]
	if tun.StrictRoute {
		t.Errorf("expected tun-in strict_route=false on windows with aiKillSwitch=true")
	}
	hasLoopback := false
	for _, cidr := range tun.RouteExcludeAddress {
		if cidr == "127.0.0.0/8" {
			hasLoopback = true
			break
		}
	}
	if !hasLoopback {
		t.Errorf("expected 127.0.0.0/8 in route_exclude_address, got %v", tun.RouteExcludeAddress)
	}
}
