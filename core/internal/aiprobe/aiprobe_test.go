package aiprobe_test

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"sync"
	"testing"
	"time"

	"chroxy-core/internal/aiprobe"
	"chroxy-core/internal/spec"
)

func loadSpec(t *testing.T) *spec.Spec {
	t.Helper()
	raw, err := os.ReadFile(filepath.Join("..", "..", "spec.json"))
	if err != nil {
		t.Fatalf("read spec: %v", err)
	}
	return spec.MustLoad(raw)
}

func TestProbeAllParallelAndGeoDetection(t *testing.T) {
	s := loadSpec(t)

	// Each endpoint sleeps 120ms; running 5 services sequentially would take >=600ms,
	// whereas concurrent execution completes well under 450ms.
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		time.Sleep(120 * time.Millisecond)
		switch r.URL.Path {
		case "/gemini":
			w.WriteHeader(http.StatusOK)
		case "/claude-trace":
			_, _ = w.Write([]byte("ip=203.0.113.5\nloc=US\n"))
		case "/claude-api":
			w.WriteHeader(http.StatusUnauthorized) // Expected without API key -> accessible
		case "/chatgpt-trace":
			_, _ = w.Write([]byte("ip=203.0.113.6\nloc=RU\n")) // Blocked country!
		case "/cursor-trace":
			_, _ = w.Write([]byte("ip=203.0.113.7\nloc=DE\n"))
		case "/cursor-api":
			w.WriteHeader(http.StatusForbidden)
			_, _ = w.Write([]byte("<html><title>Just a moment...</title></html>")) // CF challenge -> OK
		case "/perplexity-trace":
			_, _ = w.Write([]byte("ip=203.0.113.8\nloc=NL\n"))
		case "/perplexity-api":
			w.WriteHeader(http.StatusUnavailableForLegalReasons) // 451 -> blocked!
		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer srv.Close()

	ep := &aiprobe.Endpoints{
		GeminiApp:       srv.URL + "/gemini",
		ClaudeTrace:     srv.URL + "/claude-trace",
		ClaudeAPI:       srv.URL + "/claude-api",
		ChatGPTTrace:    srv.URL + "/chatgpt-trace",
		ChatGPTAPI:      srv.URL + "/chatgpt-api",
		CursorTrace:     srv.URL + "/cursor-trace",
		CursorAPI:       srv.URL + "/cursor-api",
		PerplexityTrace: srv.URL + "/perplexity-trace",
		PerplexityAPI:   srv.URL + "/perplexity-api",
	}

	t0 := time.Now()
	resp, err := aiprobe.Probe(context.Background(), s, "all", aiprobe.ProbeOptions{
		Timeout:   2 * time.Second,
		Endpoints: ep,
	})
	elapsed := time.Since(t0)
	if err != nil {
		t.Fatalf("Probe(all) error: %v", err)
	}
	if len(resp.Results) != 5 {
		t.Fatalf("expected 5 service results, got %d", len(resp.Results))
	}
	if resp.AllOK {
		t.Fatalf("expected all_ok=false because chatgpt(RU) and perplexity(451) failed")
	}
	// Parallel sanity: 2-step services take ~240ms each; sequential would be >900ms.
	if elapsed > 700*time.Millisecond {
		t.Errorf("expected parallel probe < 700ms, took %v", elapsed)
	}

	bySvc := map[string]aiprobe.ServiceProbeResult{}
	for _, r := range resp.Results {
		bySvc[r.Service] = r
	}
	if !bySvc["gemini"].OK {
		t.Errorf("gemini should be OK: %+v", bySvc["gemini"])
	}
	if !bySvc["claude"].OK || bySvc["claude"].Country != "US" {
		t.Errorf("claude should be OK (US): %+v", bySvc["claude"])
	}
	if bySvc["chatgpt"].OK || bySvc["chatgpt"].Country != "RU" {
		t.Errorf("chatgpt should fail on RU loc: %+v", bySvc["chatgpt"])
	}
	if !bySvc["cursor"].OK {
		t.Errorf("cursor should accept CF Just a moment 403: %+v", bySvc["cursor"])
	}
	if bySvc["perplexity"].OK || bySvc["perplexity"].HTTPStatus != 451 {
		t.Errorf("perplexity should fail on 451: %+v", bySvc["perplexity"])
	}
}

func TestAutoPickCleanNodeViaMockClash(t *testing.T) {
	s := loadSpec(t)

	var (
		mu       sync.Mutex
		selected = map[string]string{
			"AI-GEMINI": "🇩🇪 Bad-DE",
			"AI-CLAUDE": "🇺🇸 Clean-US",
		}
	)

	mockSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case r.Method == http.MethodGet && r.URL.Path == "/proxies":
			mu.Lock()
			gemNow := selected["AI-GEMINI"]
			mu.Unlock()
			payload := map[string]any{
				"proxies": map[string]any{
					"AI-GEMINI": map[string]any{
						"now": gemNow,
						"all": []string{"AI-GEMINI-auto", "🇩🇪 Bad-DE", "🇷🇺 RU-Excluded", "🇺🇸 Clean-US"},
					},
					"🇩🇪 Bad-DE":      map[string]any{"history": []map[string]any{{"delay": 30}}},
					"🇷🇺 RU-Excluded": map[string]any{"history": []map[string]any{{"delay": 10}}},
					"🇺🇸 Clean-US":    map[string]any{"history": []map[string]any{{"delay": 55}}},
				},
			}
			_ = json.NewEncoder(w).Encode(payload)

		case r.Method == http.MethodPut && r.URL.Path == "/proxies/AI-GEMINI":
			var body struct {
				Name string `json:"name"`
			}
			_ = json.NewDecoder(r.Body).Decode(&body)
			mu.Lock()
			selected["AI-GEMINI"] = body.Name
			mu.Unlock()
			w.WriteHeader(http.StatusNoContent)

		case r.URL.Path == "/gemini":
			mu.Lock()
			cur := selected["AI-GEMINI"]
			mu.Unlock()
			if cur == "🇺🇸 Clean-US" {
				w.WriteHeader(http.StatusOK)
				return
			}
			w.Header().Set("Location", "https://gemini.google.com/unsupported")
			w.WriteHeader(http.StatusFound)

		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer mockSrv.Close()

	res, err := aiprobe.PickCleanNode(context.Background(), s, "antigravity", aiprobe.AutoPickOptions{
		ProbeOptions: aiprobe.ProbeOptions{
			ClashAPI:     mockSrv.URL,
			Secret:       "test-secret",
			Timeout:      2 * time.Second,
			SwitchSettle: 5 * time.Millisecond,
			Endpoints: &aiprobe.Endpoints{
				GeminiApp: mockSrv.URL + "/gemini",
			},
		},
		BudgetSec: 10,
	})
	if err != nil {
		t.Fatalf("PickCleanNode error: %v", err)
	}
	if !res.Found || res.SelectedTag == nil || *res.SelectedTag != "🇺🇸 Clean-US" {
		t.Fatalf("expected Clean-US picked, got %+v", res)
	}
	if res.Service != "gemini" || res.TargetGroup != "AI-GEMINI" {
		t.Fatalf("unexpected service/group: %+v", res)
	}
}

func TestAutoPickAllViaMockClash(t *testing.T) {
	s := loadSpec(t)

	var (
		mu       sync.Mutex
		selected = map[string]string{
			"AI-GEMINI":     "🇩🇪 Bad-DE",
			"AI-CLAUDE":     "🇺🇸 Clean-US",
			"AI-CHATGPT":    "🇺🇸 Clean-US",
			"AI-CURSOR":     "🇺🇸 Clean-US",
			"AI-PERPLEXITY": "🇺🇸 Clean-US",
		}
	)

	mockSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch {
		case r.Method == http.MethodGet && r.URL.Path == "/proxies":
			mu.Lock()
			px := map[string]any{
				"🇩🇪 Bad-DE":   map[string]any{"history": []map[string]any{{"delay": 30}}},
				"🇺🇸 Clean-US": map[string]any{"history": []map[string]any{{"delay": 55}}},
			}
			for grp, cur := range selected {
				px[grp] = map[string]any{
					"now": cur,
					"all": []string{"VPN-auto", "🇩🇪 Bad-DE", "🇺🇸 Clean-US"},
				}
			}
			mu.Unlock()
			_ = json.NewEncoder(w).Encode(map[string]any{"proxies": px})

		case r.Method == http.MethodPut && filepath.Dir(r.URL.Path) == "/proxies":
			grp := filepath.Base(r.URL.Path)
			var body struct {
				Name string `json:"name"`
			}
			_ = json.NewDecoder(r.Body).Decode(&body)
			mu.Lock()
			selected[grp] = body.Name
			mu.Unlock()
			w.WriteHeader(http.StatusNoContent)

		case r.URL.Path == "/gemini":
			mu.Lock()
			cur := selected["AI-GEMINI"]
			mu.Unlock()
			if cur == "🇺🇸 Clean-US" {
				w.WriteHeader(http.StatusOK)
				return
			}
			w.Header().Set("Location", "https://gemini.google.com/faq")
			w.WriteHeader(http.StatusFound)

		case r.URL.Path == "/trace":
			_, _ = w.Write([]byte("ip=203.0.113.10\nloc=US\n"))

		case r.URL.Path == "/api":
			w.WriteHeader(http.StatusOK)

		default:
			w.WriteHeader(http.StatusNotFound)
		}
	}))
	defer mockSrv.Close()

	res, err := aiprobe.AutoPickAll(context.Background(), s, aiprobe.AutoPickOptions{
		ProbeOptions: aiprobe.ProbeOptions{
			ClashAPI:     mockSrv.URL,
			Secret:       "test-secret",
			Timeout:      2 * time.Second,
			SwitchSettle: 5 * time.Millisecond,
			Endpoints: &aiprobe.Endpoints{
				GeminiApp:       mockSrv.URL + "/gemini",
				ClaudeTrace:     mockSrv.URL + "/trace",
				ClaudeAPI:       mockSrv.URL + "/api",
				ChatGPTTrace:    mockSrv.URL + "/trace",
				ChatGPTAPI:      mockSrv.URL + "/api",
				CursorTrace:     mockSrv.URL + "/trace",
				CursorAPI:       mockSrv.URL + "/api",
				PerplexityTrace: mockSrv.URL + "/trace",
				PerplexityAPI:   mockSrv.URL + "/api",
			},
		},
		BudgetSec:      10,
		ManualServices: map[string]string{"perplexity": "Manual-Node"},
	})
	if err != nil {
		t.Fatalf("AutoPickAll error: %v", err)
	}
	if res.Aborted || len(res.Failed) != 0 || len(res.Picked) != 1 {
		t.Fatalf("unexpected AutoPickAll result: %+v", res)
	}
	if len(res.Items) != 5 {
		t.Fatalf("expected 5 items, got %d", len(res.Items))
	}
	statusBySvc := map[string]string{}
	for _, it := range res.Items {
		statusBySvc[it.Service] = it.Status
	}
	if statusBySvc["gemini"] != "picked" || statusBySvc["claude"] != "ok" || statusBySvc["perplexity"] != "skipped_manual" {
		t.Fatalf("unexpected statuses: %+v", statusBySvc)
	}
}
