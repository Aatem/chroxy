package spec_test

import (
	"os"
	"path/filepath"
	"testing"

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

func TestSpecLoadAndRegexes(t *testing.T) {
	s := loadTestSpec(t)

	if s.AppName != "Chroxy" || s.AppVersion != "1.3" || s.SingBoxVersion != "1.14.12" || s.GithubRepo != "Aatem/chroxy" {
		t.Fatalf("unexpected header fields: %+v", s)
	}
	if len(s.ReservedOutboundTags) != 10 {
		t.Fatalf("expected 10 reserved tags, got %d", len(s.ReservedOutboundTags))
	}
	if len(s.WorkVpnPool) != 0 || s.WorkVpnHostDefault != "" || s.WorkVpnSubnet != "" {
		t.Fatalf("expected empty default work_vpn fields in public spec.json, got pool=%v host=%q subnet=%q", s.WorkVpnPool, s.WorkVpnHostDefault, s.WorkVpnSubnet)
	}

	exc := s.DefaultExcludeRegex()
	for _, shouldMatch := range []string{"🇷🇺 RU Москва", "Russia 1", "Россия #2", "YouTube Fast", "Ютуб", "Info: left 10GB", "Трафик 50%"} {
		if !exc.MatchString(shouldMatch) {
			t.Errorf("expected DefaultExcludeRegex to match %q", shouldMatch)
		}
	}
	for _, shouldNotMatch := range []string{"🇳🇱 Нидерланды", "🇺🇸 США Fast", "Cyprus 1", "Trust Node"} {
		if exc.MatchString(shouldNotMatch) {
			t.Errorf("expected DefaultExcludeRegex NOT to match %q", shouldNotMatch)
		}
	}

	gPref := s.GooglePreferredRegex()
	for _, good := range []string{"🇺🇸 US-1", "USA Fast", "UK London", "🇬🇧 GB 2", "Нью-Йорк", "США #1"} {
		if !gPref.MatchString(good) {
			t.Errorf("expected GooglePreferredRegex to match %q", good)
		}
	}
	for _, bad := range []string{"Cyprus", "Russia", "RUS-1", "🇩🇪 Германия", "🇳🇱 Нидерланды"} {
		if gPref.MatchString(bad) {
			t.Errorf("expected GooglePreferredRegex NOT to match %q", bad)
		}
	}

	aiPref := s.AiPreferredRegex()
	for _, good := range []string{"🇳🇱 NL-1", "🇩🇪 Frankfurt", "🇫🇮 Finland", "🇨🇭 CH-1", "🇸🇬 Singapore"} {
		if !aiPref.MatchString(good) {
			t.Errorf("expected AiPreferredRegex to match %q", good)
		}
	}
}

func TestSpecAliasesAndDomains(t *testing.T) {
	s := loadTestSpec(t)

	cases := map[string]string{
		"claude":        "claude",
		"ai-claude":     "claude",
		"anthropic":     "claude",
		"chatgpt":       "chatgpt",
		"openai":        "chatgpt",
		"ai-chatgpt":    "chatgpt",
		"gemini":        "gemini",
		"antigravity":   "gemini",
		"google":        "gemini",
		"cursor":        "cursor",
		"ai-cursor":     "cursor",
		"perplexity":    "perplexity",
		"ai-perplexity": "perplexity",
	}
	for alias, wantID := range cases {
		svc, ok := s.FindAiService(alias)
		if !ok || svc.ID != wantID {
			t.Errorf("FindAiService(%q) = (%v, %v), want %q", alias, svc, ok, wantID)
		}
	}

	if !s.IsBlockedAiCountry("RU") || !s.IsBlockedAiCountry("by") || s.IsBlockedAiCountry("US") {
		t.Fatalf("unexpected IsBlockedAiCountry behavior")
	}

	if got := spec.NormalizeDomain("https://Sub.Example.NET:8443/path # comment"); got != "sub.example.net" {
		t.Fatalf("NormalizeDomain = %q, want sub.example.net", got)
	}
	if got := spec.NormalizeDomain("203.0.113.10"); got != "" {
		t.Fatalf("NormalizeDomain on IPv4 should be empty, got %q", got)
	}
	if got := spec.NormalizeIPv4CIDR(" 10.10.0.5/16 "); got != "10.10.0.0/16" {
		t.Fatalf("NormalizeIPv4CIDR = %q, want 10.10.0.0/16", got)
	}
	if spec.IsValidIPv4CIDR("not-cidr") || spec.IsValidIPv4CIDR("2001:db8::/32") {
		t.Fatalf("expected invalid IPv4 CIDR rejected")
	}
	pool := spec.NormalizeHostList([]string{" https://VPN1.example.com/a, vpn2.example.com ", "vpn1.example.com; 198.51.100.10", "bad host!"})
	if len(pool) != 3 || pool[0] != "vpn1.example.com" || pool[1] != "vpn2.example.com" || pool[2] != "198.51.100.10" {
		t.Fatalf("NormalizeHostList = %v", pool)
	}
}
