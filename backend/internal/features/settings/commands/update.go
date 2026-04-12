package commands

import (
	"context"

	"github.com/dominikkuenkele/citadel/backend/internal/features/settings"
	"github.com/dominikkuenkele/citadel/backend/internal/model"
)

// UpdateWeightsCommand updates ranking weights and triggers score recalc.
type UpdateWeightsCommand struct {
	Recency    float64
	Citations  float64
	Keyword    float64
	Venue      float64
	Velocity   float64
	Author     float64
	Repository settings.CommandRepository
	Scorer     settings.ScoreTrigger
}

// Execute updates weights and triggers scoring.
func (c *UpdateWeightsCommand) Execute(ctx context.Context) (model.Weights, error) {
	wmap := map[string]float64{
		"recency":   c.Recency,
		"citations": c.Citations,
		"keyword":   c.Keyword,
		"venue":     c.Venue,
		"velocity":  c.Velocity,
		"author":    c.Author,
	}
	if err := c.Repository.SetSetting(ctx, "ranking_weights", wmap); err != nil {
		return model.Weights{}, err
	}
	c.Repository.InvalidateSettingsCache()
	if c.Scorer != nil {
		c.Scorer.TriggerScores()
	}
	return model.Weights{
		Recency:   c.Recency,
		Citations: c.Citations,
		Keyword:   c.Keyword,
		Venue:     c.Venue,
		Velocity:  c.Velocity,
		Author:    c.Author,
	}, nil
}
