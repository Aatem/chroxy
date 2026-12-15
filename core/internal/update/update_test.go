package update_test

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"chroxy-core/internal/spec"
	"chroxy-core/internal/update"
)

func TestCompareVersions(t *testing.T) {
	cases := []struct {
		cur  string
		lat  string
		want int
	}{
		{"1.2", "1.3", -1},
		{"v1.3", "1.3.0", 0},
		{"1.3.0", "1.10.0", -1},
		{"1.4.0", "1.3.9", 1},
		{"1.3.0-beta.1", "1.3.0", 0},
	}
	for _, tc := range cases {
		if got := update.CompareVersions(tc.cur, tc.lat); got != tc.want {
			t.Errorf("CompareVersions(%q, %q) = %d, want %d", tc.cur, tc.lat, got, tc.want)
		}
	}
}

func TestCheckUpdateStates(t *testing.T) {
	s := &spec.Spec{AppVersion: "1.3", GithubRepo: "Aatem/chroxy"}

	t.Run("update_available_selects_platform_asset", func(t *testing.T) {
		srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if r.URL.Path != "/repos/Aatem/chroxy/releases/latest" {
				http.NotFound(w, r)
				return
			}
			_ = json.NewEncoder(w).Encode(map[string]any{
				"tag_name": "v1.4.0",
				"name":     "Chroxy v1.4.0",
				"html_url": "https://github.com/Aatem/chroxy/releases/tag/v1.4.0",
				"assets": []map[string]string{
					{"name": "Chroxy.dmg", "browser_download_url": "https://github.com/Aatem/chroxy/releases/download/v1.4.0/Chroxy.dmg"},
					{"name": "Chroxy-Setup.exe", "browser_download_url": "https://github.com/Aatem/chroxy/releases/download/v1.4.0/Chroxy-Setup.exe"},
				},
			})
		}))
		defer srv.Close()

		resMac, err := update.Check(context.Background(), s, update.CheckOptions{
			Platform: "macos",
			BaseURL:  srv.URL,
			Timeout:  2 * time.Second,
		})
		if err != nil {
			t.Fatalf("Check macos: %v", err)
		}
		if !resMac.UpdateAvailable || resMac.LatestVersion != "1.4.0" {
			t.Fatalf("unexpected mac result: %+v", resMac)
		}
		if resMac.DownloadURL != "https://github.com/Aatem/chroxy/releases/download/v1.4.0/Chroxy.dmg" {
			t.Fatalf("DownloadURL mac = %q", resMac.DownloadURL)
		}

		resWin, err := update.Check(context.Background(), s, update.CheckOptions{
			Platform: "windows",
			BaseURL:  srv.URL,
			Timeout:  2 * time.Second,
		})
		if err != nil {
			t.Fatalf("Check windows: %v", err)
		}
		if resWin.DownloadURL != "https://github.com/Aatem/chroxy/releases/download/v1.4.0/Chroxy-Setup.exe" {
			t.Fatalf("DownloadURL win = %q", resWin.DownloadURL)
		}
	})

	t.Run("no_releases_404_returns_not_available", func(t *testing.T) {
		srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			http.NotFound(w, r)
		}))
		defer srv.Close()

		res, err := update.Check(context.Background(), s, update.CheckOptions{
			Platform: "macos",
			BaseURL:  srv.URL,
		})
		if err != nil {
			t.Fatalf("expected nil err on 404, got %v", err)
		}
		if res.UpdateAvailable || res.LatestVersion != "1.3" {
			t.Fatalf("unexpected 404 result: %+v", res)
		}
	})
}
