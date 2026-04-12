package pipeline

import (
	"context"
	"log/slog"
	"time"

	"github.com/dominikkuenkele/citadel/backend/internal/model"
)

// RefreshStore is the paper-store subset needed by stale refresh stage.
type RefreshStore interface {
	QueryStaleArxiv(ctx context.Context, now time.Time, refreshNew, refreshMid, refreshOld, limit int) ([]string, error)
	ApplyEnrichmentForStale(ctx context.Context, paperID string, r *model.EnrichmentResult, now time.Time) error
}

// OpenAlexRefreshClient is the OpenAlex boundary used by stale refresh stage.
type OpenAlexRefreshClient interface {
	EnrichArxiv(
		ctx context.Context,
		baseIDs []string,
		venueScores map[string]float32,
		tier1Keywords []string,
		tier2Keywords []string,
		authorRefreshDays int,
	) (map[string]*model.EnrichmentResult, error)
}

// RunRefreshStage refreshes stale arXiv papers.
func RunRefreshStage(ctx context.Context, cfg *Config, store RefreshStore, oa OpenAlexRefreshClient) {
	now := time.Now().UTC()
	staleIDs, err := store.QueryStaleArxiv(
		ctx,
		now,
		cfg.CitationRefreshNew,
		cfg.CitationRefreshMid,
		cfg.CitationRefreshOld,
		cfg.RefreshBatchSize,
	)
	if err != nil || len(staleIDs) == 0 {
		return
	}
	slog.Info("pipeline: refreshing stale papers", "count", len(staleIDs))

	results, err := oa.EnrichArxiv(
		ctx,
		staleIDs,
		cfg.VenueScores,
		cfg.Tier1Keywords,
		cfg.Tier2Keywords,
		cfg.AuthorRefreshDays,
	)
	if err != nil {
		slog.Error("pipeline: refreshStale OpenAlex failed", "err", err)
		return
	}

	for _, baseID := range staleIDs {
		paperID := "arxiv:" + baseID
		if res, ok := results[baseID]; ok {
			if err := store.ApplyEnrichmentForStale(ctx, paperID, res, now); err != nil {
				slog.Warn("pipeline: applyEnrichmentForStale failed", "id", paperID, "err", err)
			}
		}
	}
}
