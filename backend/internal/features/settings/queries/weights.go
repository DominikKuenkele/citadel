package queries

import (
	"context"

	"github.com/dominikkuenkele/citadel/backend/internal/application"
	"github.com/dominikkuenkele/citadel/backend/internal/features/settings"
	"github.com/dominikkuenkele/citadel/backend/internal/model"
)

// GetWeightsQuery fetches ranking weights.
type GetWeightsQuery struct {
	Repository settings.QueryRepository
}

// Execute fetches weights.
func (q *GetWeightsQuery) Execute(ctx context.Context) model.Weights {
	wm := q.Repository.GetSettingWeightsMap(ctx)
	return application.WeightsFromMap(wm)
}
