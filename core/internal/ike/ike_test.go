package ike_test

import (
	"context"
	"net"
	"os"
	"path/filepath"
	"testing"
	"time"

	"chroxy-core/internal/ike"
	"chroxy-core/internal/spec"
)

func startMockIkeServer(t *testing.T, delay time.Duration, corruptSPI bool) (string, int, func()) {
	t.Helper()
	pc, err := net.ListenPacket("udp4", "127.0.0.1:0")
	if err != nil {
		t.Fatalf("listen udp4: %v", err)
	}
	stop := make(chan struct{})
	go func() {
		buf := make([]byte, 4096)
		for {
			_ = pc.SetReadDeadline(time.Now().Add(100 * time.Millisecond))
			n, addr, err := pc.ReadFrom(buf)
			select {
			case <-stop:
				return
			default:
			}
			if err != nil || n < 28 {
				continue
			}
			if buf[17] != 0x20 || buf[18] != 34 {
				continue
			}
			if delay > 0 {
				time.Sleep(delay)
			}
			resp := make([]byte, 28)
			copy(resp[0:8], buf[0:8])
			if corruptSPI {
				resp[0] ^= 0xFF
			}
			resp[17] = 0x20
			resp[18] = 34
			resp[19] = 0x20 // Response flag
			_, _ = pc.WriteTo(resp, addr)
		}
	}()
	udpAddr := pc.LocalAddr().(*net.UDPAddr)
	return udpAddr.IP.String(), udpAddr.Port, func() {
		close(stop)
		_ = pc.Close()
	}
}

func TestPickWorkTieBreakAndDedup(t *testing.T) {
	rawSpec, err := os.ReadFile(filepath.Join("..", "..", "spec.json"))
	if err != nil {
		t.Fatalf("read spec: %v", err)
	}
	s := spec.MustLoad(rawSpec)
	s.WorkVpnHostDefault = "vpn2.example.com"

	ip, port, cleanup := startMockIkeServer(t, 5*time.Millisecond, false)
	defer cleanup()

	// Both vpn1 and vpn2 resolve to the SAME mock IP -> identical RTT, so vpn2 (default) must win tie-break!
	// Unresolved host should be marked alive=false, rtt_ms=-1.
	res := ike.PickWork(context.Background(), s, ike.PickOptions{
		Hosts:   []string{"vpn1.example.com", "vpn2.example.com", "dead.example.invalid"},
		Timeout: 500 * time.Millisecond,
		Port:    port,
		ResolveFn: func(_ context.Context, _ []string, _ time.Duration) map[string][]string {
			return map[string][]string{
				"vpn1.example.com":     {ip},
				"vpn2.example.com":     {ip},
				"dead.example.invalid": {},
			}
		},
	})

	if res.TotalCount != 3 || res.AliveCount != 2 {
		t.Fatalf("unexpected counts: total=%d alive=%d", res.TotalCount, res.AliveCount)
	}
	if res.BestHost == nil || *res.BestHost != "vpn2.example.com" {
		t.Fatalf("expected tie-break winner vpn2.example.com, got %v (ranked=%v)", res.BestHost, res.RankedHosts)
	}
	if res.BestRttMs <= 0 {
		t.Fatalf("expected positive RTT, got %d", res.BestRttMs)
	}
	if res.Results[2].Alive || res.Results[2].RttMs != -1 {
		t.Fatalf("expected dead host entry alive=false rtt=-1, got %+v", res.Results[2])
	}
}

func TestPickWorkEmptyPool(t *testing.T) {
	s := &spec.Spec{}
	res := ike.PickWork(context.Background(), s, ike.PickOptions{})
	if res.TotalCount != 0 || res.AliveCount != 0 || res.BestHost != nil {
		t.Fatalf("expected empty result for empty pool, got %+v", res)
	}
}

func TestPickWorkRejectsMismatchedSPI(t *testing.T) {
	rawSpec, err := os.ReadFile(filepath.Join("..", "..", "spec.json"))
	if err != nil {
		t.Fatalf("read spec: %v", err)
	}
	s := spec.MustLoad(rawSpec)

	ip, port, cleanup := startMockIkeServer(t, 0, true)
	defer cleanup()

	res := ike.PickWork(context.Background(), s, ike.PickOptions{
		Hosts:   []string{"vpn1.example.com"},
		Timeout: 300 * time.Millisecond,
		Port:    port,
		ResolveFn: func(_ context.Context, _ []string, _ time.Duration) map[string][]string {
			return map[string][]string{"vpn1.example.com": {ip}}
		},
	})
	if res.AliveCount != 0 || res.BestHost != nil {
		t.Fatalf("mismatched SPI must be rejected, got %+v", res)
	}
}
