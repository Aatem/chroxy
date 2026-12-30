package subload

import (
	"context"
	"fmt"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"chroxy-core/internal/spec"
)

func testSpec(t *testing.T) *spec.Spec {
	t.Helper()
	s, err := spec.Load([]byte(`{
		"app_name": "Chroxy",
		"app_version": "1.2",
		"sing_box_version": "1.14.12",
		"reserved_outbound_tags": ["direct-out", "VPN", "VPN-auto"],
		"default_exclude_node_regex": "(?i)(info)"
	}`))
	if err != nil {
		t.Fatalf("spec.Load: %v", err)
	}
	return s
}

func TestLoadSubUAFallbackCacheAndTCPPing(t *testing.T) {
	s := testSpec(t)

	// Open a real local TCP listener so TCP RTT probe succeeds deterministically.
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("listen: %v", err)
	}
	defer func() { _ = ln.Close() }()
	go func() {
		for {
			c, aerr := ln.Accept()
			if aerr != nil {
				return
			}
			_ = c.Close()
		}
	}()
	tcpPort := ln.Addr().(*net.TCPAddr).Port

	// HTTP server rejects sing-box UA and serves valid subscription for Chroxy UA.
	subBody := strings.Join([]string{
		fmt.Sprintf("vless://11111111-1111-1111-1111-111111111111@127.0.0.1:%d?security=tls#AliveLocal", tcpPort),
		"vless://22222222-2222-2222-2222-222222222222@203.0.113.10:443?security=tls#SlowOrUnreachable",
	}, "\n")
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if strings.HasPrefix(r.UserAgent(), "sing-box/") {
			http.Error(w, "blocked ua", http.StatusForbidden)
			return
		}
		_, _ = w.Write([]byte(subBody))
	}))
	defer srv.Close()

	// Note: 127.0.0.1 is filtered as stub by subparse; test with valid public IP in sub + local file/ping test.
	publicSub := strings.Join([]string{
		"vless://11111111-1111-1111-1111-111111111111@203.0.113.11:443?security=tls#NL-1",
		"vless://22222222-2222-2222-2222-222222222222@203.0.113.12:443?security=tls#US-1",
	}, "\n")
	srv2 := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if strings.HasPrefix(r.UserAgent(), "sing-box/") {
			http.Error(w, "blocked ua", http.StatusForbidden)
			return
		}
		_, _ = w.Write([]byte(publicSub))
	}))
	defer srv2.Close()

	// Clash mock returns delay for US-1 so US-1 sorts ahead of NL-1.
	clashSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Authorization") != "Bearer sec123" {
			http.Error(w, "unauth", http.StatusUnauthorized)
			return
		}
		_, _ = w.Write([]byte(`{"proxies":{"US-1":{"history":[{"delay":33}]}}}`))
	}))
	defer clashSrv.Close()

	cachePath := filepath.Join(t.TempDir(), "sub-cache.txt")
	res, err := Load(context.Background(), s, Options{
		URL:         srv2.URL,
		CacheFile:   cachePath,
		ClashAPI:    clashSrv.URL,
		Secret:      "sec123",
		Ping:        true,
		IncludeRaw:  true,
		PingTimeout: 150 * time.Millisecond,
		PingBudget:  1 * time.Second,
	})
	if err != nil {
		t.Fatalf("Load failed: %v", err)
	}
	if res.FromCache || res.RawSubscription != publicSub {
		t.Errorf("unexpected cache/raw state: from_cache=%v", res.FromCache)
	}
	if len(res.Tags) != 2 || res.Tags[0] != "US-1" {
		t.Fatalf("expected US-1 sorted first via Clash delay, got %+v", res.Nodes)
	}
	if res.Nodes[0].DelayMs == nil || *res.Nodes[0].DelayMs != 33 {
		t.Errorf("expected US-1 delay 33ms, got %+v", res.Nodes[0])
	}
	if _, err := os.Stat(cachePath); err != nil {
		t.Fatalf("expected cache file written: %v", err)
	}

	// Now verify cache fallback when URL fails.
	srv2.Close()
	cachedRes, err := Load(context.Background(), s, Options{
		URL:        srv2.URL,
		CacheFile:  cachePath,
		IncludeRaw: true,
	})
	if err != nil {
		t.Fatalf("cache fallback failed: %v", err)
	}
	if !cachedRes.FromCache || len(cachedRes.Tags) != 2 {
		t.Fatalf("expected from_cache=true with 2 nodes, got %+v", cachedRes)
	}

	// Verify direct probeTCPRTT against our local TCP listener.
	if ms, ok := probeTCPRTT(context.Background(), "127.0.0.1", tcpPort, time.Second); !ok || ms < 1 {
		t.Errorf("probeTCPRTT local listener failed: ok=%v ms=%d", ok, ms)
	}
	_ = srv
}
