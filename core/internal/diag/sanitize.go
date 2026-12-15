package diag

import "regexp"

var (
	proxyURIRe   = regexp.MustCompile(`(?i)(vless|ss|trojan|vmess|hysteria2|hy2)://\S+`)
	bearerRe     = regexp.MustCompile(`(?i)(Bearer\s+)[A-Za-z0-9._-]+`)
	httpURLRe    = regexp.MustCompile(`https?://[^\s"'<>]+`)
	allowedURLRe = regexp.MustCompile(`(?i)^https?://(github\.com|api\.github\.com|raw\.githubusercontent\.com|www\.wintun\.net|ya\.ru|yandex\.ru|www\.youtube\.com|www\.gstatic\.com|api\.openai\.com)(/|$)`)
)

// SanitizeText strips proxy URIs, Bearer tokens, and non-allowlisted HTTP(S) URLs
// from diagnostic logs consistently across macOS and Windows.
func SanitizeText(input string) string {
	if input == "" {
		return ""
	}
	s := proxyURIRe.ReplaceAllString(input, "<URI_СКРЫТ>")
	s = bearerRe.ReplaceAllString(s, "${1}<СЕКРЕТ_СКРЫТ>")
	s = httpURLRe.ReplaceAllStringFunc(s, func(u string) string {
		if allowedURLRe.MatchString(u) {
			return u
		}
		return "<URL_СКРЫТ>"
	})
	return s
}
