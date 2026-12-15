package route_test

import (
	"context"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"chroxy-core/internal/config"
	"chroxy-core/internal/route"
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

func boolPtr(v bool) *bool { return &v }

func TestGoldenRouteCases(t *testing.T) {
	s := loadTestSpec(t)
	raw, err := os.ReadFile(filepath.Join("..", "..", "..", "shared", "tests", "route-test-cases.json"))
	if err != nil {
		t.Fatalf("read golden fixture: %v", err)
	}
	var doc struct {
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
	if err := json.Unmarshal(raw, &doc); err != nil {
		t.Fatalf("parse golden fixture: %v", err)
	}

	for _, tc := range doc.Cases {
		t.Run(tc.Name, func(t *testing.T) {
			st := doc.Settings
			st.Mode = tc.Mode
			st.WorkVpnEnabled = boolPtr(true)
			st.AiSeparateNode = boolPtr(true)
			got, err := route.TestDomain(context.Background(), s, tc.Domain, route.Options{
				Settings: st,
				Lists:    doc.Lists,
			})
			if err != nil {
				t.Fatalf("TestDomain(%q): %v", tc.Domain, err)
			}
			if tc.ExpectedDomain != "" && got.Domain != tc.ExpectedDomain {
				t.Errorf("domain = %q, want %q", got.Domain, tc.ExpectedDomain)
			}
			if got.Kind != tc.ExpectedKind {
				t.Errorf("kind = %q, want %q", got.Kind, tc.ExpectedKind)
			}
			if tc.ExpectedService != "" && got.Service != tc.ExpectedService {
				t.Errorf("service = %q, want %q", got.Service, tc.ExpectedService)
			}
			if tc.ExpectedOutbound != "" && got.Outbound != tc.ExpectedOutbound {
				t.Errorf("outbound = %q, want %q", got.Outbound, tc.ExpectedOutbound)
			}
			if tc.ExpectedTitleContains != "" && !strings.Contains(strings.ToLower(got.Title), strings.ToLower(tc.ExpectedTitleContains)) {
				t.Errorf("title = %q missing %q", got.Title, tc.ExpectedTitleContains)
			}
		})
	}
}

func TestInvalidDomainAndLoadSettingsAndLists(t *testing.T) {
	s := loadTestSpec(t)
	if _, err := route.TestDomain(context.Background(), s, "not a domain!", route.Options{}); err == nil {
		t.Fatalf("expected error on invalid domain")
	}

	dir := t.TempDir()
	profPath := filepath.Join(dir, "profile.json")
	if err := os.WriteFile(profPath, []byte(`{"settings":{"mode":"global"},"lists":{"direct":["gosuslugi.ru"]}}`), 0o600); err != nil {
		t.Fatal(err)
	}
	st, lists, err := route.LoadSettingsAndLists(profPath, "")
	if err != nil {
		t.Fatalf("LoadSettingsAndLists: %v", err)
	}
	if !st.EffectiveGlobalMode() || len(lists.Direct) != 1 || lists.Direct[0] != "gosuslugi.ru" {
		t.Fatalf("unexpected loaded settings/lists: %+v %+v", st, lists)
	}
}
