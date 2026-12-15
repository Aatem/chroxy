package subparse_test

import (
	"encoding/base64"
	"encoding/json"
	"os"
	"path/filepath"
	"reflect"
	"testing"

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

func TestParseSubscriptionGoldenFixtures(t *testing.T) {
	s := loadTestSpec(t)
	sharedTests := filepath.Join("..", "..", "..", "shared", "tests")

	for _, pair := range []struct {
		subFile string
		expFile string
	}{
		{"sub-mixed.txt", "expected-sub-mixed.json"},
		{"sub-clash.yaml", "expected-sub-clash.json"},
	} {
		t.Run(pair.subFile, func(t *testing.T) {
			rawSub, err := os.ReadFile(filepath.Join(sharedTests, pair.subFile))
			if err != nil {
				t.Fatal(err)
			}
			rawExp, err := os.ReadFile(filepath.Join(sharedTests, pair.expFile))
			if err != nil {
				t.Fatal(err)
			}
			var exp struct {
				Tags         []string `json:"tags"`
				FilteredTags []string `json:"filtered_tags"`
			}
			if err := json.Unmarshal(rawExp, &exp); err != nil {
				t.Fatal(err)
			}
			got, err := subparse.ParseSubscription(s, string(rawSub), subparse.ParseOptions{UseDefaultFilter: true})
			if err != nil {
				t.Fatalf("ParseSubscription: %v", err)
			}
			if !reflect.DeepEqual(got.Tags, exp.Tags) {
				t.Errorf("tags = %v, want %v", got.Tags, exp.Tags)
			}
			if len(exp.FilteredTags) > 0 && !reflect.DeepEqual(got.FilteredTags, exp.FilteredTags) {
				t.Errorf("filtered_tags = %v, want %v", got.FilteredTags, exp.FilteredTags)
			}
		})
	}
}

func TestReservedTagsAndUrlSafeBase64(t *testing.T) {
	s := loadTestSpec(t)

	// Build 10 nodes named after every reserved tag
	var lines string
	for i, rt := range s.ReservedOutboundTags {
		lines += "vless://11111111-1111-1111-1111-111111111111@srv" + string(rune('a'+i)) + ".example.net:443?security=tls#" + rt + "\n"
	}
	// Encode as URL-safe base64 without padding
	b64 := base64.RawURLEncoding.EncodeToString([]byte(lines))
	got, err := subparse.ParseSubscription(s, b64, subparse.ParseOptions{})
	if err != nil {
		t.Fatalf("ParseSubscription base64: %v", err)
	}
	if got.Format != "base64" {
		t.Fatalf("format = %q, want base64", got.Format)
	}
	if len(got.Outbounds) != len(s.ReservedOutboundTags) {
		t.Fatalf("parsed %d outbounds, want %d", len(got.Outbounds), len(s.ReservedOutboundTags))
	}
	for _, tag := range got.Tags {
		if s.IsReservedTag(tag) {
			t.Errorf("tag %q collided with reserved tag!", tag)
		}
	}
}

func TestParseSingleURIAllProtocolsAndEdgeCases(t *testing.T) {
	vmessJSON := `{"v":"2","ps":"VMess Node","add":"vm.example.net","port":"443","id":"aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa","aid":0,"net":"ws","host":"cdn.example.net","path":"/ws","tls":"tls"}`
	vmessURI := "vmess://" + base64.StdEncoding.EncodeToString([]byte(vmessJSON))
	ssLegacy := "ss://" + base64.StdEncoding.EncodeToString([]byte("aes-256-gcm:pass+word@ss1.example.net:8388")) + "#SS+Legacy"
	ssSIP002 := "ss://" + base64.RawURLEncoding.EncodeToString([]byte("chacha20-ietf-poly1305:secret")) + "@[2001:db8::1]:8388#SSv6"

	valid := []struct {
		name     string
		uri      string
		wantType string
	}{
		{"vless-reality", "vless://11111111-1111-1111-1111-111111111111@vl.example.net:443?security=reality&pbk=PUBKEY123&sid=ab12&sni=example.com&flow=xtls-rprx-vision#VL", "vless"},
		{"trojan-grpc", "trojan://secret%2Bpass@tr.example.net:443?type=grpc&serviceName=mygrpc&sni=tr.example.net#TR", "trojan"},
		{"hy2-salamander", "hy2://pass123@hy.example.net:8443?obfs=salamander&obfs-password=obfspw&sni=hy.example.net#HY2", "hysteria2"},
		{"vmess-ws", vmessURI, "vmess"},
		{"ss-legacy", ssLegacy, "shadowsocks"},
		{"ss-sip002-ipv6", ssSIP002, "shadowsocks"},
	}
	for _, tc := range valid {
		t.Run(tc.name, func(t *testing.T) {
			ob, err := subparse.ParseSingleURI(tc.uri)
			if err != nil {
				t.Fatalf("ParseSingleURI(%s): %v", tc.name, err)
			}
			if ob["type"] != tc.wantType {
				t.Errorf("type = %v, want %q", ob["type"], tc.wantType)
			}
		})
	}

	invalid := []string{
		"",
		"http://example.net:80",
		"vless://@vl.example.net:443",
		"vless://uuid@127.0.0.1:443#LocalStub",
		"vless://uuid@vl.example.net:99999#BadPort",
		"vless://uuid@vl.example.net:443?security=reality#MissingPbk",
		"trojan://@tr.example.net:443",
		"vmess://not-valid-base64!!!",
		"ss://not-valid-base64!!!",
	}
	for _, raw := range invalid {
		if _, err := subparse.ParseSingleURI(raw); err == nil {
			t.Errorf("expected error for invalid URI %q", raw)
		}
	}
}

func TestSelectGooglePreferredNodesAndQueryPreservesPlus(t *testing.T) {
	s := loadTestSpec(t)
	m := subparse.ParseQueryMap("pbk=abc+def%2Bghi&sid=01")
	if m["pbk"] != "abc+def+ghi" {
		t.Fatalf("ParseQueryMap mangled '+': got %q", m["pbk"])
	}

	obs := []subparse.Outbound{
		{"tag": "🇺🇸 US-East"},
		{"tag": "🇬🇧 London"},
		{"tag": "🇩🇪 Frankfurt"},
		{"tag": "🇷🇺 US YouTube"},
	}
	pref := subparse.SelectGooglePreferredNodes(s, obs)
	if len(pref) != 2 {
		t.Fatalf("expected 2 Google preferred nodes, got %d: %+v", len(pref), pref)
	}
}

func FuzzParseSub(f *testing.F) {
	s, err := spec.Load(mustReadSpec())
	if err != nil {
		f.Fatalf("load spec: %v", err)
	}
	f.Add("")
	f.Add("vless://11111111-1111-1111-1111-111111111111@vl.example.net:443?security=tls#US")
	f.Add("proxies:\n  - name: NL\n    type: vless\n    server: nl.example.net\n    port: 443\n    uuid: 11111111-1111-1111-1111-111111111111\n")
	f.Add("ss://YWVzLTI1Ni1nY206cGFzcw==@ss.example.net:8388#SS")
	f.Add("vmess://e30=")

	f.Fuzz(func(t *testing.T, raw string) {
		// ParseSubscription must never panic on arbitrary untrusted subscription input.
		res, err := subparse.ParseSubscription(s, raw, subparse.ParseOptions{UseDefaultFilter: true})
		if err != nil {
			return
		}
		for _, tag := range res.Tags {
			if s.IsReservedTag(tag) {
				t.Fatalf("fuzz produced reserved tag %q", tag)
			}
		}
	})
}

func mustReadSpec() []byte {
	raw, err := os.ReadFile(filepath.Join("..", "..", "spec.json"))
	if err != nil {
		panic(err)
	}
	return raw
}
