package pipeline

import (
	"context"
	"fmt"
	"log/slog"
	"strings"
	"time"

	"github.com/dominikkuenkele/citadel/backend/internal/infrastructure/db"
	"github.com/dominikkuenkele/citadel/backend/internal/model"
)

// OpenAlexEnricher is the enrich-client boundary used by the application layer.
type OpenAlexEnricher interface {
	EnrichByIDMap(
		ctx context.Context,
		idMap map[string]string,
		venueScores map[string]float32,
		tier1Keywords []string,
		tier2Keywords []string,
		authorRefreshDays int,
	) (map[string]*model.EnrichmentResult, error)
}

// EnrichStore is the paper-store subset needed by the enrich stage.
type EnrichStore interface {
	QueryPendingEnrich(ctx context.Context, limit int) ([]db.PendingEnrichPaper, error)
	QueryFailedEnrichByPolicy(ctx context.Context, limit, maxRetries, retryAfterHours int) ([]db.PendingEnrichPaper, error)
	MarkEnrichFailed(ctx context.Context, paperID, reason string, now time.Time) error
	MarkEnrichNoRetry(ctx context.Context, paperID, reason string, now time.Time) error
	ApplyEnrichments(ctx context.Context, updates []db.EnrichmentUpdate, now time.Time) error
}

// EnrichStageResult contains enrich stage execution outcome.
type EnrichStageResult struct {
	Enriched int
	NotFound int
	HasMore  bool
}

// RunEnrichStage executes one enrich batch.
func RunEnrichStage(ctx context.Context, cfg *Config, store EnrichStore, enricher OpenAlexEnricher) (EnrichStageResult, error) {
	pending, err := store.QueryPendingEnrich(ctx, cfg.EnrichBatchSize)
	if err != nil {
		return EnrichStageResult{}, err
	}

	if cfg.EnrichRetryFailed {
		retryLimit := cfg.EnrichRetryBatch
		if retryLimit <= 0 {
			retryLimit = cfg.EnrichBatchSize / 4
			if retryLimit < 1 {
				retryLimit = 1
			}
		}

		failed, ferr := store.QueryFailedEnrichByPolicy(ctx, retryLimit, cfg.EnrichMaxRetries, cfg.EnrichRetryAfterH)
		if ferr != nil {
			slog.Warn("pipeline: failed-enrich retry query failed", "err", ferr)
		} else if len(failed) > 0 {
			seen := make(map[string]struct{}, len(pending))
			for _, p := range pending {
				seen[p.ID] = struct{}{}
			}
			for _, p := range failed {
				if _, ok := seen[p.ID]; ok {
					continue
				}
				pending = append(pending, p)
				if len(pending) >= cfg.EnrichBatchSize {
					break
				}
			}
		}
	}

	res := EnrichStageResult{HasMore: len(pending) >= cfg.EnrichBatchSize}
	if len(pending) == 0 {
		slog.Info("pipeline: nothing to enrich")
		return res, nil
	}

	// Mark papers with no usable identifier as permanently failed before
	// sending anything to OpenAlex.
	now := time.Now().UTC()
	filtered := pending[:0]
	for _, p := range pending {
		if p.LookupID == "" {
			slog.Info("pipeline: paper has no doi, skipping permanently", "id", p.ID)
			if ferr := store.MarkEnrichNoRetry(ctx, p.ID, "has no doi", now); ferr != nil {
				slog.Warn("pipeline: markEnrichNoRetry failed", "id", p.ID, "err", ferr)
			}
			continue
		}
		filtered = append(filtered, p)
	}
	pending = filtered

	if len(pending) == 0 {
		slog.Info("pipeline: all pending papers had no doi")
		return res, nil
	}

	idMap := make(map[string]string, len(pending))
	arxivLookups := make([]string, 0)
	for _, p := range pending {
		idMap[p.ID] = p.LookupID
		if strings.HasPrefix(p.LookupID, "ARXIV:") {
			arxivLookups = append(arxivLookups, p.LookupID)
		}
	}

	slog.Info("pipeline: enriching pending papers", "count", len(pending))
	if len(arxivLookups) > 0 {
		slog.Info("pipeline: arXiv lookup sample",
			"count", len(arxivLookups),
			"sample", strings.Join(sampleStrings(arxivLookups, 5), ", "),
		)
	}

	results, err := enricher.EnrichByIDMap(
		ctx,
		idMap,
		cfg.VenueScores,
		cfg.Tier1Keywords,
		cfg.Tier2Keywords,
		cfg.AuthorRefreshDays,
	)
	if err != nil {
		slog.Error("pipeline: OpenAlex enrich failed", "err", err)
		now := time.Now().UTC()
		for _, p := range pending {
			if ferr := store.MarkEnrichFailed(ctx, p.ID, fmt.Sprintf("OpenAlex API error: %v", err), now); ferr != nil {
				slog.Warn("pipeline: markEnrichFailed failed", "id", p.ID, "err", ferr)
			}
		}
		if cfg.EnrichCooldownSec > 0 {
			select {
			case <-ctx.Done():
				return res, nil
			case <-time.After(time.Duration(cfg.EnrichCooldownSec) * time.Second):
			}
		}
		return res, nil
	}

	slog.Info("pipeline: OA enrich results", "queried", len(pending), "found", len(results))

	now = time.Now().UTC()
	updates := make([]db.EnrichmentUpdate, 0, len(results))
	missingArxiv := make([]string, 0)
	for _, p := range pending {
		if item, ok := results[p.ID]; ok {
			updates = append(updates, db.EnrichmentUpdate{PaperID: p.ID, Result: item})
			continue
		}

		slog.Debug("pipeline: paper not found in OA", "id", p.ID, "lookup_id", p.LookupID)
		if strings.HasPrefix(p.LookupID, "ARXIV:") {
			missingArxiv = append(missingArxiv, p.LookupID)
		}
		if ferr := store.MarkEnrichFailed(ctx, p.ID, "not found in OpenAlex", now); ferr != nil {
			slog.Warn("pipeline: markEnrichFailed failed", "id", p.ID, "err", ferr)
		}
		res.NotFound++
	}

	if len(updates) > 0 {
		if err := store.ApplyEnrichments(ctx, updates, now); err != nil {
			return EnrichStageResult{}, fmt.Errorf("pipeline batch apply enrichments: %w", err)
		}
		res.Enriched = len(updates)
	}

	if len(missingArxiv) > 0 {
		slog.Warn("pipeline: arXiv papers missing from OpenAlex results",
			"count", len(missingArxiv),
			"sample", strings.Join(sampleStrings(missingArxiv, 10), ", "),
		)
	}

	slog.Info("pipeline: enrich stage done",
		"enriched", res.Enriched,
		"not_found", res.NotFound,
		"hasMore", res.HasMore,
	)
	return res, nil
}

func sampleStrings(items []string, n int) []string {
	if len(items) <= n {
		return items
	}
	return items[:n]
}
