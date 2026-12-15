package update

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"strconv"
	"strings"
	"time"

	"chroxy-core/internal/spec"
)

const defaultGitHubAPIBase = "https://api.github.com"

// CheckOptions configures GitHub Releases update verification.
type CheckOptions struct {
	Repo           string
	CurrentVersion string
	Platform       string
	BaseURL        string
	Timeout        time.Duration
}

// CheckResult is the JSON output of `chroxy-core check-update`.
type CheckResult struct {
	CurrentVersion  string `json:"current_version"`
	LatestVersion   string `json:"latest_version"`
	UpdateAvailable bool   `json:"update_available"`
	ReleaseURL      string `json:"release_url"`
	DownloadURL     string `json:"download_url"`
	ReleaseName     string `json:"release_name,omitempty"`
	PublishedAt     string `json:"published_at,omitempty"`
	CheckedAt       string `json:"checked_at"`
}

type githubRelease struct {
	TagName     string        `json:"tag_name"`
	Name        string        `json:"name"`
	HTMLURL     string        `json:"html_url"`
	PublishedAt string        `json:"published_at"`
	Draft       bool          `json:"draft"`
	Prerelease  bool          `json:"prerelease"`
	Assets      []githubAsset `json:"assets"`
}

type githubAsset struct {
	Name               string `json:"name"`
	BrowserDownloadURL string `json:"browser_download_url"`
}

func parseVersionParts(raw string) []int {
	v := strings.TrimSpace(raw)
	v = strings.TrimPrefix(v, "v")
	v = strings.TrimPrefix(v, "V")
	if idx := strings.IndexAny(v, "-+"); idx >= 0 {
		v = v[:idx]
	}
	if v == "" {
		return nil
	}
	segments := strings.Split(v, ".")
	parts := make([]int, 0, len(segments))
	for _, seg := range segments {
		n, err := strconv.Atoi(strings.TrimSpace(seg))
		if err != nil {
			n = 0
		}
		parts = append(parts, n)
	}
	return parts
}

// CompareVersions returns -1 if current < latest, 0 if equal, 1 if current > latest.
func CompareVersions(current, latest string) int {
	a := parseVersionParts(current)
	b := parseVersionParts(latest)
	maxLen := len(a)
	if len(b) > maxLen {
		maxLen = len(b)
	}
	for i := 0; i < maxLen; i++ {
		va, vb := 0, 0
		if i < len(a) {
			va = a[i]
		}
		if i < len(b) {
			vb = b[i]
		}
		if va < vb {
			return -1
		}
		if va > vb {
			return 1
		}
	}
	return 0
}

func selectDownloadURL(rel githubRelease, platform string) string {
	plat := strings.ToLower(strings.TrimSpace(platform))
	switch plat {
	case "windows", "win", "win32", "win64":
		for _, a := range rel.Assets {
			if strings.EqualFold(a.Name, "Chroxy-Setup.exe") || strings.HasSuffix(strings.ToLower(a.Name), ".exe") {
				if a.BrowserDownloadURL != "" {
					return a.BrowserDownloadURL
				}
			}
		}
		for _, a := range rel.Assets {
			if strings.HasSuffix(strings.ToLower(a.Name), ".zip") && a.BrowserDownloadURL != "" {
				return a.BrowserDownloadURL
			}
		}
	case "macos", "darwin", "mac":
		for _, a := range rel.Assets {
			if strings.EqualFold(a.Name, "Chroxy.dmg") || strings.HasSuffix(strings.ToLower(a.Name), ".dmg") {
				if a.BrowserDownloadURL != "" {
					return a.BrowserDownloadURL
				}
			}
		}
	}
	return rel.HTMLURL
}

// Check queries GitHub Releases API for the latest Chroxy version.
func Check(ctx context.Context, s *spec.Spec, opts CheckOptions) (*CheckResult, error) {
	repo := strings.Trim(strings.TrimSpace(opts.Repo), "/")
	if repo == "" && s != nil {
		repo = strings.Trim(strings.TrimSpace(s.GithubRepo), "/")
	}
	if repo == "" {
		repo = "Aatem/chroxy"
	}

	curVer := strings.TrimSpace(opts.CurrentVersion)
	if curVer == "" && s != nil {
		curVer = strings.TrimSpace(s.AppVersion)
	}
	curClean := strings.TrimPrefix(strings.TrimPrefix(curVer, "v"), "V")

	baseURL := strings.TrimRight(strings.TrimSpace(opts.BaseURL), "/")
	if baseURL == "" {
		baseURL = defaultGitHubAPIBase
	}

	timeout := opts.Timeout
	if timeout <= 0 {
		timeout = 7 * time.Second
	}

	reqCtx, cancel := context.WithTimeout(ctx, timeout)
	defer cancel()

	endpoint := fmt.Sprintf("%s/repos/%s/releases/latest", baseURL, repo)
	req, err := http.NewRequestWithContext(reqCtx, http.MethodGet, endpoint, nil)
	if err != nil {
		return nil, fmt.Errorf("некорректный URL проверки обновлений: %w", err)
	}
	req.Header.Set("Accept", "application/vnd.github+json")
	req.Header.Set("User-Agent", "Chroxy/"+curClean)

	client := &http.Client{Timeout: timeout}
	resp, err := client.Do(req)
	if err != nil {
		return nil, err
	}
	defer func() { _ = resp.Body.Close() }()

	checkedAt := time.Now().UTC().Format(time.RFC3339)

	// 404 means repository has no published releases yet — treat gracefully as up-to-date.
	if resp.StatusCode == http.StatusNotFound {
		return &CheckResult{
			CurrentVersion:  curClean,
			LatestVersion:   curClean,
			UpdateAvailable: false,
			ReleaseURL:      fmt.Sprintf("https://github.com/%s/releases", repo),
			DownloadURL:     fmt.Sprintf("https://github.com/%s/releases", repo),
			CheckedAt:       checkedAt,
		}, nil
	}

	if resp.StatusCode < 200 || resp.StatusCode >= 300 {
		return nil, fmt.Errorf("GitHub API вернул HTTP %d", resp.StatusCode)
	}

	body, err := io.ReadAll(io.LimitReader(resp.Body, 2<<20))
	if err != nil {
		return nil, fmt.Errorf("ошибка чтения ответа GitHub API: %w", err)
	}

	var rel githubRelease
	if err := json.Unmarshal(body, &rel); err != nil {
		return nil, fmt.Errorf("ошибка разбора ответа GitHub API: %w", err)
	}

	latestClean := strings.TrimPrefix(strings.TrimPrefix(strings.TrimSpace(rel.TagName), "v"), "V")
	if latestClean == "" {
		latestClean = curClean
	}
	releaseURL := strings.TrimSpace(rel.HTMLURL)
	if releaseURL == "" {
		releaseURL = fmt.Sprintf("https://github.com/%s/releases/latest", repo)
	}
	downloadURL := selectDownloadURL(rel, opts.Platform)
	if downloadURL == "" {
		downloadURL = releaseURL
	}

	avail := !rel.Draft && !rel.Prerelease && CompareVersions(curClean, latestClean) < 0
	return &CheckResult{
		CurrentVersion:  curClean,
		LatestVersion:   latestClean,
		UpdateAvailable: avail,
		ReleaseURL:      releaseURL,
		DownloadURL:     downloadURL,
		ReleaseName:     strings.TrimSpace(rel.Name),
		PublishedAt:     strings.TrimSpace(rel.PublishedAt),
		CheckedAt:       checkedAt,
	}, nil
}
