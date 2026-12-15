package humanize_test

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"chroxy-core/internal/humanize"
)

func TestGoldenHumanizeCases(t *testing.T) {
	raw, err := os.ReadFile(filepath.Join("..", "..", "..", "shared", "tests", "humanize-error-cases.json"))
	if err != nil {
		t.Fatalf("read golden fixture: %v", err)
	}
	var cases []struct {
		Name            string `json:"name"`
		Input           string `json:"input"`
		ExpectedRule    string `json:"expected_rule"`
		ExpectedMessage string `json:"expected_message"`
	}
	if err := json.Unmarshal(raw, &cases); err != nil {
		t.Fatalf("parse golden fixture: %v", err)
	}
	for _, tc := range cases {
		t.Run(tc.Name, func(t *testing.T) {
			got := humanize.Error(tc.Input, 0)
			if got.MatchedRule != tc.ExpectedRule {
				t.Errorf("rule = %q, want %q (msg=%q)", got.MatchedRule, tc.ExpectedRule, got.Message)
			}
			if got.Message != tc.ExpectedMessage {
				t.Errorf("msg = %q, want %q", got.Message, tc.ExpectedMessage)
			}
		})
	}
}

func TestFormatHTTPStatus(t *testing.T) {
	tests := []struct {
		code int
		sub  string
	}{
		{0, "Нет ответа"},
		{401, "401"},
		{403, "403"},
		{404, "404"},
		{429, "429"},
		{502, "502"},
		{418, "418"},
	}
	for _, tc := range tests {
		got := humanize.FormatHTTPStatus(tc.code)
		if !strings.Contains(got, tc.sub) {
			t.Errorf("FormatHTTPStatus(%d) = %q, want substring %q", tc.code, got, tc.sub)
		}
	}
}

func TestEdgeCasesAndTruncation(t *testing.T) {
	if got := humanize.Error("", 503); got.MatchedRule != "http_status" || !strings.Contains(got.Message, "503") {
		t.Fatalf("empty raw + http 503 = %+v", got)
	}
	if got := humanize.Error("   ", 0); got.MatchedRule != "empty" {
		t.Fatalf("whitespace raw = %+v", got)
	}

	stackOnly := "at FunctionA\ngoroutine 1 [running]:\nActual useful error line"
	if got := humanize.Error(stackOnly, 0); got.Message != "Actual useful error line" || got.MatchedRule != "fallback" {
		t.Fatalf("stack skip failed: %+v", got)
	}

	longLine := strings.Repeat("а", 300)
	got := humanize.Error(longLine, 0)
	if len([]rune(got.Message)) != 240 || !strings.HasSuffix(got.Message, "…") {
		t.Fatalf("expected 240-rune truncation with ellipsis, got len=%d msg=%q", len([]rune(got.Message)), got.Message)
	}
}
