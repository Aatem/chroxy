package nodes

import (
	"encoding/json"
	"fmt"
	"regexp"
	"sort"
	"strings"

	"chroxy-core/internal/spec"
)

// NodeInput represents a node entry with optional latency.
type NodeInput struct {
	Tag     string `json:"tag"`
	DelayMs *int   `json:"delay_ms,omitempty"`
	Delay   *int   `json:"delay,omitempty"`
}

// TopNode is a ranked node returned by filter-top-nodes.
type TopNode struct {
	Tag     string `json:"tag"`
	DelayMs *int   `json:"delay_ms,omitempty"`
	Label   string `json:"label"`
}

// FilterResult is the JSON output of `chroxy-core filter-top-nodes`.
type FilterResult struct {
	Nodes           []TopNode `json:"nodes"`
	TotalCandidates int       `json:"total_candidates"`
	ExcludedCount   int       `json:"excluded_count"`
	ActiveTag       string    `json:"active_tag,omitempty"`
	ActiveLabel     string    `json:"active_label,omitempty"`
}

type clashHistoryItem struct {
	Delay int `json:"delay"`
}

type clashProxyItem struct {
	All     []string           `json:"all"`
	Now     string             `json:"now"`
	History []clashHistoryItem `json:"history"`
}

type filterEnvelope struct {
	Nodes   []NodeInput               `json:"nodes"`
	Proxies map[string]clashProxyItem `json:"proxies"`
	Group   string                    `json:"group"`
}

// FilterOptions configures top-node selection.
type FilterOptions struct {
	Limit        int
	Group        string
	ExcludeRegex string
}

// FilterTopNodesJSON accepts either a JSON array of nodes, `{"nodes": [...]}`,
// or a Clash API `/proxies` payload `{"proxies": {...}}`.
func FilterTopNodesJSON(s *spec.Spec, rawJSON []byte, opts FilterOptions) (*FilterResult, error) {
	trimmed := strings.TrimSpace(string(rawJSON))
	if trimmed == "" {
		return &FilterResult{Nodes: []TopNode{}}, nil
	}

	var (
		candidates  []NodeInput
		activeTag   string
		activeLabel string
	)

	if strings.HasPrefix(trimmed, "[") {
		if err := json.Unmarshal([]byte(trimmed), &candidates); err != nil {
			return nil, fmt.Errorf("некорректный JSON-массив узлов: %w", err)
		}
	} else {
		var env filterEnvelope
		if err := json.Unmarshal([]byte(trimmed), &env); err != nil {
			return nil, fmt.Errorf("некорректный JSON узлов: %w", err)
		}
		if len(env.Proxies) > 0 {
			group := strings.TrimSpace(opts.Group)
			if group == "" {
				group = strings.TrimSpace(env.Group)
			}
			if group == "" {
				group = "VPN"
			}
			grp, ok := env.Proxies[group]
			if !ok {
				return &FilterResult{Nodes: []TopNode{}}, nil
			}
			activeTag = strings.TrimSpace(grp.Now)
			activeLabel = activeTag
			if (activeTag == "VPN-auto" || activeTag == "AI-GEMINI-auto") && activeTag != "" {
				if subGrp, exists := env.Proxies[activeTag]; exists && strings.TrimSpace(subGrp.Now) != "" {
					activeLabel = "Авто · " + strings.TrimSpace(subGrp.Now)
				}
			}
			for _, tag := range grp.All {
				var dPtr *int
				if item, exists := env.Proxies[tag]; exists && len(item.History) > 0 {
					if d := item.History[len(item.History)-1].Delay; d > 0 {
						dv := d
						dPtr = &dv
					}
				}
				candidates = append(candidates, NodeInput{Tag: tag, DelayMs: dPtr})
			}
		} else {
			candidates = env.Nodes
		}
	}

	res, err := FilterTopNodes(s, candidates, opts)
	if err != nil {
		return nil, err
	}
	res.ActiveTag = activeTag
	res.ActiveLabel = activeLabel
	return res, nil
}

// FilterTopNodes filters out reserved and excluded (info/RU/YouTube) nodes,
// sorts by latency ascending then tag name, and limits to top N.
func FilterTopNodes(s *spec.Spec, input []NodeInput, opts FilterOptions) (*FilterResult, error) {
	var excRe *regexp.Regexp
	var err error
	if strings.TrimSpace(opts.ExcludeRegex) != "" {
		excRe, err = spec.CompileCompatRegex(opts.ExcludeRegex)
		if err != nil {
			return nil, fmt.Errorf("некорректный exclude-regex: %w", err)
		}
	} else if s != nil {
		excRe = s.DefaultExcludeRegex()
	}

	const unmeasured = 999999
	type scored struct {
		tag     string
		delay   int
		hasData bool
	}
	seen := make(map[string]struct{}, len(input))
	kept := make([]scored, 0, len(input))
	excluded := 0

	for _, item := range input {
		tag := strings.TrimSpace(item.Tag)
		if tag == "" {
			continue
		}
		low := strings.ToLower(tag)
		if _, dup := seen[low]; dup {
			continue
		}
		seen[low] = struct{}{}

		if s != nil && s.IsReservedTag(tag) {
			excluded++
			continue
		}
		if excRe != nil && excRe.MatchString(tag) {
			excluded++
			continue
		}

		delayVal := unmeasured
		hasData := false
		if item.DelayMs != nil && *item.DelayMs > 0 {
			delayVal = *item.DelayMs
			hasData = true
		} else if item.Delay != nil && *item.Delay > 0 {
			delayVal = *item.Delay
			hasData = true
		}
		kept = append(kept, scored{tag: tag, delay: delayVal, hasData: hasData})
	}

	sort.Slice(kept, func(i, j int) bool {
		if kept[i].delay != kept[j].delay {
			return kept[i].delay < kept[j].delay
		}
		return kept[i].tag < kept[j].tag
	})

	totalValid := len(kept)
	if opts.Limit > 0 && len(kept) > opts.Limit {
		kept = kept[:opts.Limit]
	}

	outNodes := make([]TopNode, 0, len(kept))
	for _, k := range kept {
		tn := TopNode{
			Tag:   k.tag,
			Label: k.tag,
		}
		if k.hasData {
			d := k.delay
			tn.DelayMs = &d
			tn.Label = fmt.Sprintf("%s · %d мс", k.tag, d)
		}
		outNodes = append(outNodes, tn)
	}

	return &FilterResult{
		Nodes:           outNodes,
		TotalCandidates: totalValid,
		ExcludedCount:   excluded,
	}, nil
}
