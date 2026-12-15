package route

import (
	"context"
	"encoding/json"
	"fmt"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"

	"chroxy-core/internal/config"
	"chroxy-core/internal/spec"
)

// Options configures a route-test evaluation.
type Options struct {
	Settings   config.Settings
	Lists      config.Lists
	RulesDir   string
	SingBoxBin string
	ConfigPath string
	ResolveDNS bool
}

// Result is the JSON output of `chroxy-core route-test`.
type Result struct {
	Domain       string `json:"domain"`
	Kind         string `json:"kind"` // "direct" | "work-vpn" | "work" | "ai" | "vpn" | "reject"
	Service      string `json:"service,omitempty"`
	ServiceLabel string `json:"service_label,omitempty"`
	Outbound     string `json:"outbound"`
	Title        string `json:"title"`
	Rule         string `json:"rule"`
	Matched      string `json:"matched,omitempty"`
	DNS          string `json:"dns,omitempty"`
}

func matchDomainList(domain string, items []string) string {
	for _, raw := range items {
		item := spec.NormalizeDomain(raw)
		if item == "" {
			continue
		}
		if domain == item || strings.HasSuffix(domain, "."+item) {
			return item
		}
	}
	return ""
}

func matchSRS(ctx context.Context, singBoxBin, srsPath, domain string) bool {
	if strings.TrimSpace(singBoxBin) == "" || strings.TrimSpace(srsPath) == "" {
		return false
	}
	if _, err := os.Stat(singBoxBin); err != nil {
		return false
	}
	if fi, err := os.Stat(srsPath); err != nil || fi.Size() <= 0 {
		return false
	}
	cmdCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()
	cmd := exec.CommandContext(cmdCtx, singBoxBin, "rule-set", "match", "-f", "binary", srsPath, domain)
	out, _ := cmd.CombinedOutput()
	return strings.Contains(string(out), "match ")
}

type singBoxConfigSubset struct {
	Route struct {
		Final   string `json:"final"`
		RuleSet []struct {
			Tag  string `json:"tag"`
			Path string `json:"path"`
		} `json:"rule_set"`
	} `json:"route"`
}

func loadConfigRuleSets(cfgPath string) (map[string]string, bool) {
	paths := make(map[string]string)
	if strings.TrimSpace(cfgPath) == "" {
		return paths, false
	}
	data, err := os.ReadFile(cfgPath)
	if err != nil {
		return paths, false
	}
	var parsed singBoxConfigSubset
	if err := json.Unmarshal(data, &parsed); err != nil {
		return paths, false
	}
	for _, rs := range parsed.Route.RuleSet {
		if rs.Tag != "" && rs.Path != "" {
			paths[rs.Tag] = rs.Path
		}
	}
	return paths, strings.EqualFold(strings.TrimSpace(parsed.Route.Final), "VPN")
}

// LoadSettingsAndLists reads a settings JSON file (which may also wrap settings/lists from a profile or build request).
func LoadSettingsAndLists(settingsPath, listsPath string) (config.Settings, config.Lists, error) {
	var st config.Settings
	var lists config.Lists

	if strings.TrimSpace(settingsPath) != "" {
		raw, err := os.ReadFile(settingsPath)
		if err != nil {
			return st, lists, fmt.Errorf("чтение настроек %s: %w", settingsPath, err)
		}
		var env struct {
			Settings *config.Settings `json:"settings"`
			Lists    *config.Lists    `json:"lists"`
		}
		if err := json.Unmarshal(raw, &env); err == nil && env.Settings != nil {
			st = *env.Settings
			if env.Lists != nil {
				lists = *env.Lists
			}
		} else {
			if err := json.Unmarshal(raw, &st); err != nil {
				return st, lists, fmt.Errorf("разбор JSON настроек %s: %w", settingsPath, err)
			}
		}
	}

	if strings.TrimSpace(listsPath) != "" {
		raw, err := os.ReadFile(listsPath)
		if err != nil {
			return st, lists, fmt.Errorf("чтение списков %s: %w", listsPath, err)
		}
		var env struct {
			Lists *config.Lists `json:"lists"`
		}
		if err := json.Unmarshal(raw, &env); err == nil && env.Lists != nil {
			lists = *env.Lists
		} else {
			var directLists config.Lists
			if err := json.Unmarshal(raw, &directLists); err != nil {
				return st, lists, fmt.Errorf("разбор JSON списков %s: %w", listsPath, err)
			}
			lists = directLists
		}
	}

	return st, lists, nil
}

// TestDomain determines how Chroxy routes a domain given spec, settings, lists, and optional sing-box rule-sets.
func TestDomain(ctx context.Context, s *spec.Spec, rawInput string, opts Options) (*Result, error) {
	domain := strings.TrimLeft(spec.NormalizeHost(rawInput), ".")
	if !spec.IsValidDomain(domain) {
		return nil, fmt.Errorf("Введите корректный домен (например, example.com), а не '%s'.", rawInput)
	}

	cfgRuleSets, cfgGlobal := loadConfigRuleSets(opts.ConfigPath)
	resolveSrs := func(tag string) string {
		if p, ok := cfgRuleSets[tag]; ok && p != "" {
			return p
		}
		if strings.TrimSpace(opts.RulesDir) != "" {
			return filepath.Join(opts.RulesDir, tag+".srs")
		}
		return ""
	}

	st := opts.Settings
	workEnabled := true
	if st.WorkVpnEnabled != nil {
		workEnabled = *st.WorkVpnEnabled
	}
	workHost := st.EffectiveWorkHost(s)
	workPool := st.EffectiveWorkPool(s)
	workSubnet := st.EffectiveWorkSubnet(s)
	workCheckHost := st.EffectiveWorkCheckHost(s)
	workAuto := true
	if st.WorkVpnAutoHost != nil {
		workAuto = *st.WorkVpnAutoHost
	}
	aiDed := st.EffectiveAiDedicated()
	adsBlock := st.EffectiveAdsBlock()
	globalVpn := st.EffectiveGlobalMode()
	if !globalVpn && st.Mode == "" && st.GlobalVpnMode == nil && cfgGlobal {
		globalVpn = true
	}

	directList := append(append([]string{}, opts.Lists.DirectDomains...), opts.Lists.Direct...)
	aiList := append(append([]string{}, opts.Lists.AiDomains...), opts.Lists.Ai...)
	workList := append(append([]string{}, opts.Lists.WorkDomains...), opts.Lists.Work...)
	vpnList := append(append([]string{}, opts.Lists.VpnDomains...), opts.Lists.Vpn...)

	directCheck := make([]string, 0, len(directList)+len(workPool)+1)
	if workEnabled && workHost != "" && !spec.IsValidIPv4(workHost) {
		directCheck = append(directCheck, workHost)
	}
	if workEnabled && workAuto {
		for _, ph := range workPool {
			if !spec.IsValidIPv4(ph) {
				directCheck = append(directCheck, ph)
			}
		}
	}
	directCheck = append(directCheck, directList...)

	legacyAiNode := strings.TrimSpace(st.AiSelectedNode)
	if legacyAiNode == "" {
		legacyAiNode = strings.TrimSpace(st.AiNode)
	}
	useLegacyAi := aiDed && len(st.AiServices) == 0 && len(st.AiServiceNodes) == 0 && legacyAiNode != ""

	res := &Result{
		Domain:   domain,
		Kind:     "direct",
		Outbound: "direct-out",
		Title:    "Напрямую (по умолчанию)",
		Rule:     "не найден в списках",
	}

	switch {
	case workEnabled && workCheckHost != "" && !spec.IsValidIPv4(workCheckHost) && (domain == workCheckHost || strings.HasSuffix(domain, "."+workCheckHost)):
		res.Kind = "work-vpn"
		res.Outbound = "direct-out"
		if workSubnet != "" {
			res.Title = fmt.Sprintf("Через доп. VPN (%s)", workSubnet)
		} else {
			res.Title = "Через дополнительный IKEv2 VPN"
		}
		res.Rule = "автоматически (проверочный хост IKEv2)"
		res.Matched = workCheckHost

	case matchDomainList(domain, directCheck) != "":
		m := matchDomainList(domain, directCheck)
		res.Kind = "direct"
		res.Outbound = "direct-out"
		res.Title = "Напрямую"
		res.Rule = fmt.Sprintf("ручной список (%s)", m)
		res.Matched = m

	case adsBlock && matchSRS(ctx, opts.SingBoxBin, resolveSrs("ads"), domain):
		res.Kind = "reject"
		res.Outbound = "block"
		res.Title = "Заблокировано (реклама)"
		res.Rule = "автосписок ads.srs"
		res.Matched = "ads.srs"

	default:
		if svc, matchedDom := s.MatchAiServiceByDomain(domain); svc != nil {
			res.Kind = "ai"
			res.Service = svc.ID
			res.ServiceLabel = svc.Label
			res.Matched = matchedDom
			res.Title = fmt.Sprintf("ИИ-узел (%s)", svc.Label)
			if useLegacyAi {
				res.Outbound = "AI"
				res.Rule = fmt.Sprintf("общий ИИ-узел для %s (%s)", svc.Label, matchedDom)
			} else {
				res.Outbound = svc.SelectorTag
				isManual := false
				if aiDed {
					if v := strings.TrimSpace(st.AiServiceNodes[svc.ID]); v != "" && !strings.EqualFold(v, "auto") {
						isManual = true
					} else if cfg, ok := st.AiServices[svc.ID]; ok && cfg.Auto != nil && !*cfg.Auto {
						isManual = true
					}
				}
				if isManual {
					res.Rule = fmt.Sprintf("отдельный узел для %s (%s)", svc.Label, matchedDom)
				} else {
					res.Rule = fmt.Sprintf("сервис ИИ %s (%s)", svc.Label, matchedDom)
				}
			}
		} else if m := matchDomainList(domain, aiList); m != "" {
			res.Kind = "ai"
			res.Matched = m
			if useLegacyAi {
				res.Outbound = "AI"
				res.Title = "ИИ-узел (отдельный)"
			} else if aiDed {
				res.Outbound = "VPN"
				res.Title = "ИИ-узел (отдельный)"
			} else {
				res.Outbound = "VPN"
				res.Title = "Через VPN (ИИ)"
			}
			res.Rule = fmt.Sprintf("ручной список ИИ (%s)", m)
		} else if matchSRS(ctx, opts.SingBoxBin, resolveSrs("ai"), domain) {
			res.Kind = "ai"
			res.Matched = "ai.srs"
			if useLegacyAi {
				res.Outbound = "AI"
				res.Title = "ИИ-узел (отдельный)"
			} else if aiDed {
				res.Outbound = "VPN"
				res.Title = "ИИ-узел (отдельный)"
			} else {
				res.Outbound = "VPN"
				res.Title = "Через VPN (ИИ)"
			}
			res.Rule = "автосписок ai.srs"
		} else if globalVpn {
			res.Kind = "vpn"
			res.Outbound = "VPN"
			res.Title = "Через VPN (весь трафик)"
			res.Rule = "режим «Весь трафик через VPN»"
		} else if m := matchDomainList(domain, workList); m != "" {
			res.Kind = "work"
			res.Outbound = "VPN"
			res.Title = "Через VPN (рабочий домен)"
			res.Rule = fmt.Sprintf("ручной список (%s)", m)
			res.Matched = m
		} else if m := matchDomainList(domain, vpnList); m != "" {
			res.Kind = "vpn"
			res.Outbound = "VPN"
			res.Title = "Через VPN"
			res.Rule = fmt.Sprintf("ручной список (%s)", m)
			res.Matched = m
		} else if matchSRS(ctx, opts.SingBoxBin, resolveSrs("ru-only"), domain) {
			res.Kind = "direct"
			res.Outbound = "direct-out"
			res.Title = "Напрямую (РФ)"
			res.Rule = "автосписок ru-only.srs"
			res.Matched = "ru-only.srs"
		} else {
			for _, tag := range s.VpnRuleSetTags {
				if matchSRS(ctx, opts.SingBoxBin, resolveSrs(tag), domain) {
					res.Kind = "vpn"
					res.Outbound = "VPN"
					res.Title = "Через VPN"
					res.Rule = fmt.Sprintf("автосписок %s.srs", tag)
					res.Matched = tag + ".srs"
					break
				}
			}
		}
	}

	if opts.ResolveDNS {
		res.DNS = resolveDNSNote(ctx, domain)
	}

	return res, nil
}

func resolveDNSNote(ctx context.Context, domain string) string {
	rCtx, cancel := context.WithTimeout(ctx, 2*time.Second)
	defer cancel()
	ips, err := net.DefaultResolver.LookupIP(rCtx, "ip4", domain)
	if err != nil || len(ips) == 0 {
		return "DNS: не разрешился"
	}
	for _, ip := range ips {
		if v4 := ip.To4(); v4 != nil {
			s := v4.String()
			if strings.HasPrefix(s, "198.19.") {
				return fmt.Sprintf("DNS: %s (FakeIP)", s)
			}
			return "DNS: " + s
		}
	}
	return "DNS: не разрешился"
}
