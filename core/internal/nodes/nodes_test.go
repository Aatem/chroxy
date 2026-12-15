package nodes_test

import (
	"os"
	"path/filepath"
	"testing"

	"chroxy-core/internal/nodes"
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

func intPtr(v int) *int { return &v }

func TestFilterTopNodesExcludesReservedAndSortsByDelay(t *testing.T) {
	s := loadTestSpec(t)
	input := []nodes.NodeInput{
		{Tag: "VPN-auto", DelayMs: intPtr(10)},
		{Tag: "direct-out", DelayMs: intPtr(5)},
		{Tag: "🇷🇺 Россия 1", DelayMs: intPtr(15)},
		{Tag: "Info: осталось 5GB", DelayMs: intPtr(20)},
		{Tag: "🇳🇱 NL-Fast", DelayMs: intPtr(42)},
		{Tag: "🇩🇪 DE-Slow", DelayMs: intPtr(120)},
		{Tag: "🇫🇮 FI-NoPing"},
		{Tag: "🇺🇸 US-Mid", Delay: intPtr(85)},
		{Tag: "🇳🇱 nl-fast", DelayMs: intPtr(999)}, // case-insensitive dup
	}

	res, err := nodes.FilterTopNodes(s, input, nodes.FilterOptions{Limit: 3})
	if err != nil {
		t.Fatalf("FilterTopNodes: %v", err)
	}
	if res.ExcludedCount != 4 {
		t.Fatalf("ExcludedCount = %d, want 4", res.ExcludedCount)
	}
	if res.TotalCandidates != 4 {
		t.Fatalf("TotalCandidates = %d, want 4", res.TotalCandidates)
	}
	if len(res.Nodes) != 3 {
		t.Fatalf("len(Nodes) = %d, want 3", len(res.Nodes))
	}
	wantOrder := []string{"🇳🇱 NL-Fast", "🇺🇸 US-Mid", "🇩🇪 DE-Slow"}
	for i, want := range wantOrder {
		if res.Nodes[i].Tag != want {
			t.Errorf("node[%d] = %q, want %q", i, res.Nodes[i].Tag, want)
		}
	}
	if res.Nodes[0].Label != "🇳🇱 NL-Fast · 42 мс" {
		t.Errorf("unexpected label: %q", res.Nodes[0].Label)
	}
}

func TestFilterTopNodesJSONClashPayload(t *testing.T) {
	s := loadTestSpec(t)
	payload := []byte(`{
		"proxies": {
			"VPN": {"now": "VPN-auto", "all": ["VPN-auto", "🇩🇪 DE-1", "🇳🇱 NL-1", "🇷🇺 RU-1"]},
			"VPN-auto": {"now": "🇳🇱 NL-1", "all": ["🇩🇪 DE-1", "🇳🇱 NL-1"]},
			"🇩🇪 DE-1": {"history": [{"delay": 110}]},
			"🇳🇱 NL-1": {"history": [{"delay": 55}]},
			"🇷🇺 RU-1": {"history": [{"delay": 12}]}
		}
	}`)

	res, err := nodes.FilterTopNodesJSON(s, payload, nodes.FilterOptions{Group: "VPN", Limit: 5})
	if err != nil {
		t.Fatalf("FilterTopNodesJSON: %v", err)
	}
	if res.ActiveTag != "VPN-auto" || res.ActiveLabel != "Авто · 🇳🇱 NL-1" {
		t.Fatalf("active = (%q, %q)", res.ActiveTag, res.ActiveLabel)
	}
	if len(res.Nodes) != 2 || res.Nodes[0].Tag != "🇳🇱 NL-1" || res.Nodes[1].Tag != "🇩🇪 DE-1" {
		t.Fatalf("unexpected nodes: %+v", res.Nodes)
	}
}

func TestFilterTopNodesJSONEdgeCases(t *testing.T) {
	s := loadTestSpec(t)

	res, err := nodes.FilterTopNodesJSON(s, []byte("   "), nodes.FilterOptions{})
	if err != nil || len(res.Nodes) != 0 {
		t.Fatalf("empty input = (%+v, %v)", res, err)
	}

	if _, err := nodes.FilterTopNodesJSON(s, []byte(`[{"tag":`), nodes.FilterOptions{}); err == nil {
		t.Fatalf("expected error on invalid JSON array")
	}

	if _, err := nodes.FilterTopNodes(s, nil, nodes.FilterOptions{ExcludeRegex: "[unclosed"}); err == nil {
		t.Fatalf("expected error on invalid ExcludeRegex")
	}
}
