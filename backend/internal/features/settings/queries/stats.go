package queries

import (
	"context"

	"github.com/dominikkuenkele/citadel/backend/internal/features/settings"
)

// GetStatsQuery fetches paper statistics.
type GetStatsQuery struct {
	Repository settings.QueryRepository
}

// Stats aggregates paper counts by state.
type Stats struct {
	TotalPapers         int
	PeerReviewed        int
	Preprints           int
	Bookmarked          int
	Starred             int
	Hidden              int
	Enriched            int
	Unenriched          int
	Embedded            int
	Unembedded          int
	EmbedBacklog        int
	EnrichBacklog       int
	EnrichThroughputPH  int
	EnrichETASeconds    int
	PipelineStateCounts map[string]int
}

// Execute fetches stats.
func (q *GetStatsQuery) Execute(ctx context.Context) (Stats, error) {
	counts, err := q.Repository.GetPaperCounts(ctx)
	if err != nil {
		return Stats{}, err
	}

	stateCounts := map[string]int{}
	if sc, err := q.Repository.GetPipelineStateCounts(ctx); err == nil {
		stateCounts = sc
	}

	embedBacklog := counts.Total - counts.Embedded
	enrichBacklog := counts.Total - counts.Enriched

	enrichBatch := q.Repository.GetSettingInt(ctx, "enrich_batch_size", 1000)
	enrichIntervalSec := q.Repository.GetSettingInt(ctx, "enrich_interval_seconds", 30)
	if enrichBatch < 0 {
		enrichBatch = 0
	}
	if enrichIntervalSec <= 0 {
		enrichIntervalSec = 30
	}

	enrichThroughputPH := 0
	if enrichIntervalSec > 0 {
		enrichThroughputPH = (3600 / enrichIntervalSec) * enrichBatch
	}

	enrichETASeconds := 0
	if enrichBacklog > 0 && enrichThroughputPH > 0 {
		enrichETASeconds = (enrichBacklog*3600 + enrichThroughputPH - 1) / enrichThroughputPH
	}

	return Stats{
		TotalPapers:         counts.Total,
		PeerReviewed:        counts.PeerReviewed,
		Preprints:           counts.Total - counts.PeerReviewed,
		Bookmarked:          counts.Bookmarked,
		Starred:             counts.Starred,
		Hidden:              counts.Hidden,
		Enriched:            counts.Enriched,
		Unenriched:          counts.Total - counts.Enriched,
		Embedded:            counts.Embedded,
		Unembedded:          counts.Total - counts.Embedded,
		EmbedBacklog:        embedBacklog,
		EnrichBacklog:       enrichBacklog,
		EnrichThroughputPH:  enrichThroughputPH,
		EnrichETASeconds:    enrichETASeconds,
		PipelineStateCounts: stateCounts,
	}, nil
}
