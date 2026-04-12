package application

import (
	"github.com/dominikkuenkele/citadel/backend/internal/model"
)

// WeightsFromMap converts the raw settings map to a typed Weights struct.
func WeightsFromMap(wm map[string]float64) model.Weights {
	return model.Weights{
		Recency:   OrDefault(wm["recency"], 0.15),
		Citations: OrDefault(wm["citations"], 0.10),
		Keyword:   OrDefault(wm["keyword"], 0.25),
		Venue:     OrDefault(wm["venue"], 0.25),
		Velocity:  OrDefault(wm["velocity"], 0.15),
		Author:    OrDefault(wm["author"], 0.10),
	}
}

// OrDefault returns v if non-zero; otherwise returns def.
func OrDefault(v, def float64) float64 {
	if v == 0 {
		return def
	}
	return v
}

// UniqueStrings removes duplicate strings while preserving order.
func UniqueStrings(items []string) []string {
	seen := make(map[string]struct{}, len(items))
	out := make([]string, 0, len(items))
	for _, item := range items {
		if _, ok := seen[item]; ok {
			continue
		}
		seen[item] = struct{}{}
		out = append(out, item)
	}
	return out
}
