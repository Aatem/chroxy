package spec

import (
	"encoding/json"
	"fmt"
	"net"
	"regexp"
	"strings"
)

// AiService defines a single AI service and its routing/probe metadata from spec.json.
type AiService struct {
	ID          string   `json:"id"`
	Label       string   `json:"label"`
	SelectorTag string   `json:"selector_tag"`
	Aliases     []string `json:"aliases"`
	Domains     []string `json:"domains"`
	CidrsV4     []string `json:"cidrs_v4"`
	CidrsV6     []string `json:"cidrs_v6"`
}

// Spec mirrors chroxy/shared/spec.json (SSOT).
type Spec struct {
	AppName                  string            `json:"app_name"`
	AppVersion               string            `json:"app_version"`
	BundleID                 string            `json:"bundle_id"`
	SingBoxVersion           string            `json:"sing_box_version"`
	GithubRepo               string            `json:"github_repo"`
	SubscriptionReferralURL  string            `json:"subscription_referral_url"`
	WorkVpnHostDefault       string            `json:"work_vpn_host_default"`
	WorkVpnSubnet            string            `json:"work_vpn_subnet"`
	WorkVpnCheckHostDefault  string            `json:"work_vpn_check_host_default"`
	WorkVpnPool              []string          `json:"work_vpn_pool"`
	ReservedOutboundTags     []string          `json:"reserved_outbound_tags"`
	AiBlockedCidrsV4         []string          `json:"ai_blocked_cidrs_v4"`
	AiBlockedCidrsV6         []string          `json:"ai_blocked_cidrs_v6"`
	AiServices               []AiService       `json:"ai_services"`
	RuleSetOrder             []string          `json:"rule_set_order"`
	RuleSetSources           map[string]string `json:"rule_set_sources"`
	VpnRuleSetTags           []string          `json:"vpn_rule_set_tags"`
	DefaultExcludeNodeRegex  string            `json:"default_exclude_node_regex"`
	GooglePreferredNodeRegex string            `json:"google_preferred_node_regex"`
	AiPreferredNodeRegex     string            `json:"ai_preferred_node_regex"`
	BlockedAiCountryCodes    []string          `json:"blocked_ai_country_codes"`

	reservedLower map[string]struct{}
	blockedCC     map[string]struct{}
	defaultExcRe  *regexp.Regexp
	googlePrefRe  *regexp.Regexp
	aiPrefRe      *regexp.Regexp
}

// Load parses and validates embedded spec.json bytes.
func Load(raw []byte) (*Spec, error) {
	var s Spec
	if err := json.Unmarshal(raw, &s); err != nil {
		return nil, fmt.Errorf("parse spec.json: %w", err)
	}
	s.reservedLower = make(map[string]struct{}, len(s.ReservedOutboundTags))
	for _, t := range s.ReservedOutboundTags {
		s.reservedLower[strings.ToLower(strings.TrimSpace(t))] = struct{}{}
	}
	s.blockedCC = make(map[string]struct{}, len(s.BlockedAiCountryCodes))
	for _, cc := range s.BlockedAiCountryCodes {
		s.blockedCC[strings.ToUpper(strings.TrimSpace(cc))] = struct{}{}
	}
	var err error
	if s.DefaultExcludeNodeRegex != "" {
		if s.defaultExcRe, err = CompileCompatRegex(s.DefaultExcludeNodeRegex); err != nil {
			return nil, fmt.Errorf("compile default_exclude_node_regex: %w", err)
		}
	}
	if s.GooglePreferredNodeRegex != "" {
		if s.googlePrefRe, err = CompileCompatRegex(s.GooglePreferredNodeRegex); err != nil {
			return nil, fmt.Errorf("compile google_preferred_node_regex: %w", err)
		}
	}
	if s.AiPreferredNodeRegex != "" {
		if s.aiPrefRe, err = CompileCompatRegex(s.AiPreferredNodeRegex); err != nil {
			return nil, fmt.Errorf("compile ai_preferred_node_regex: %w", err)
		}
	}
	return &s, nil
}

// MustLoad parses spec.json or panics.
func MustLoad(raw []byte) *Spec {
	s, err := Load(raw)
	if err != nil {
		panic(err)
	}
	return s
}

var (
	reNegLookbehindClass = regexp.MustCompile(`\(\?<!\[([^\^\]]+)\]\)`)
	reNegLookaheadClass  = regexp.MustCompile(`\(\?!\[([^\^\]]+)\]\)`)
	reDomain             = regexp.MustCompile(`^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$`)
)

// CompileCompatRegex compiles a regex with Go RE2, translating common PCRE
// negative character-class lookarounds (like (?<![A-Za-z]) and (?![A-Za-z]))
// into RE2-compatible boundary groups.
func CompileCompatRegex(pattern string) (*regexp.Regexp, error) {
	if re, err := regexp.Compile(pattern); err == nil {
		return re, nil
	}
	converted := reNegLookbehindClass.ReplaceAllString(pattern, `(?:^|[^$1])`)
	converted = reNegLookaheadClass.ReplaceAllString(converted, `(?:$|[^$1])`)
	converted = strings.ReplaceAll(converted, `(?<!\w)`, `(?:^|\W)`)
	converted = strings.ReplaceAll(converted, `(?!\w)`, `(?:$|\W)`)
	return regexp.Compile(converted)
}

func (s *Spec) DefaultExcludeRegex() *regexp.Regexp  { return s.defaultExcRe }
func (s *Spec) GooglePreferredRegex() *regexp.Regexp { return s.googlePrefRe }
func (s *Spec) AiPreferredRegex() *regexp.Regexp     { return s.aiPrefRe }

// IsReservedTag checks whether tag collides with any reserved outbound tag (case-insensitive).
func (s *Spec) IsReservedTag(tag string) bool {
	_, ok := s.reservedLower[strings.ToLower(strings.TrimSpace(tag))]
	return ok
}

// IsBlockedAiCountry checks whether an ISO country code is blocked for AI services.
func (s *Spec) IsBlockedAiCountry(cc string) bool {
	_, ok := s.blockedCC[strings.ToUpper(strings.TrimSpace(cc))]
	return ok
}

// FindAiService resolves an AI service by ID or any alias from spec.json (case-insensitive).
func (s *Spec) FindAiService(nameOrAlias string) (*AiService, bool) {
	q := strings.ToLower(strings.TrimSpace(nameOrAlias))
	if q == "" {
		return nil, false
	}
	for i := range s.AiServices {
		svc := &s.AiServices[i]
		if strings.EqualFold(svc.ID, q) || strings.EqualFold(svc.SelectorTag, q) {
			return svc, true
		}
		for _, a := range svc.Aliases {
			if strings.EqualFold(a, q) {
				return svc, true
			}
		}
	}
	return nil, false
}

// MatchAiServiceByDomain finds the first AI service whose domains match the given normalized domain.
func (s *Spec) MatchAiServiceByDomain(domain string) (*AiService, string) {
	d := strings.ToLower(strings.TrimSpace(domain))
	for i := range s.AiServices {
		svc := &s.AiServices[i]
		for _, sd := range svc.Domains {
			sdLow := strings.ToLower(sd)
			if d == sdLow || strings.HasSuffix(d, "."+sdLow) {
				return svc, sdLow
			}
		}
	}
	return nil, ""
}

// NormalizeHost strips scheme, path, port, and surrounding whitespace, lowercasing the host.
func NormalizeHost(raw string) string {
	s := strings.ToLower(strings.TrimSpace(raw))
	if s == "" {
		return ""
	}
	if strings.HasPrefix(s, "https://") {
		s = s[len("https://"):]
	} else if strings.HasPrefix(s, "http://") {
		s = s[len("http://"):]
	}
	if idx := strings.IndexByte(s, '/'); idx >= 0 {
		s = s[:idx]
	}
	if idx := strings.IndexByte(s, '?'); idx >= 0 {
		s = s[:idx]
	}
	if idx := strings.IndexByte(s, '#'); idx >= 0 {
		s = s[:idx]
	}
	// Strip port only if not a bare IPv6 literal
	if strings.HasPrefix(s, "[") {
		if end := strings.IndexByte(s, ']'); end > 0 {
			s = s[1:end]
		}
	} else if strings.Count(s, ":") == 1 {
		if idx := strings.IndexByte(s, ':'); idx >= 0 {
			s = s[:idx]
		}
	}
	return strings.TrimSpace(s)
}

// IsValidIPv4 returns true if raw is a valid IPv4 address.
func IsValidIPv4(raw string) bool {
	ip := net.ParseIP(strings.TrimSpace(raw))
	return ip != nil && ip.To4() != nil && !strings.Contains(raw, ":")
}

// IsValidDomain returns true if raw is a valid DNS domain name (not a bare IPv4).
func IsValidDomain(raw string) bool {
	h := strings.TrimLeft(strings.ToLower(strings.TrimSpace(raw)), ".")
	if h == "" || IsValidIPv4(h) {
		return false
	}
	return reDomain.MatchString(h)
}

// IsValidHostOrIP returns true if raw normalizes to a valid IPv4 address or DNS domain name.
func IsValidHostOrIP(raw string) bool {
	h := NormalizeHost(raw)
	if h == "" {
		return false
	}
	return IsValidIPv4(h) || IsValidDomain(h)
}

// NormalizeIPv4CIDR parses an IPv4 CIDR string and returns its canonical representation, or "" if invalid.
func NormalizeIPv4CIDR(raw string) string {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return ""
	}
	ip, ipNet, err := net.ParseCIDR(trimmed)
	if err != nil || ip == nil || ip.To4() == nil {
		return ""
	}
	if _, bits := ipNet.Mask.Size(); bits != 32 {
		return ""
	}
	return ipNet.String()
}

// IsValidIPv4CIDR returns true if raw is a valid IPv4 CIDR block.
func IsValidIPv4CIDR(raw string) bool {
	return NormalizeIPv4CIDR(raw) != ""
}

// NormalizeHostList splits comma/whitespace/semicolon separated host items, normalizes, validates, and deduplicates them.
func NormalizeHostList(items []string) []string {
	seen := make(map[string]struct{}, len(items))
	out := make([]string, 0, len(items))
	for _, raw := range items {
		fields := strings.FieldsFunc(raw, func(r rune) bool {
			return r == ',' || r == ';' || r == ' ' || r == '\t' || r == '\n' || r == '\r'
		})
		for _, f := range fields {
			h := NormalizeHost(f)
			if h == "" || (!IsValidIPv4(h) && !IsValidDomain(h)) {
				continue
			}
			if _, dup := seen[h]; dup {
				continue
			}
			seen[h] = struct{}{}
			out = append(out, h)
		}
	}
	return out
}

// NormalizeDomain cleans comments, schemes, leading dots, paths, and ports, returning empty string if invalid.
func NormalizeDomain(raw string) string {
	if idx := strings.IndexByte(raw, '#'); idx >= 0 {
		raw = raw[:idx]
	}
	h := strings.TrimLeft(NormalizeHost(raw), ".")
	if !IsValidDomain(h) {
		return ""
	}
	return h
}
