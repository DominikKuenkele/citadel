package pipeline

import (
	"context"
	"log/slog"

	"github.com/dominikkuenkele/citadel/backend/internal/infrastructure/ranker"
	"github.com/dominikkuenkele/citadel/backend/internal/model"
)

// ScoreStore is the paper-store subset needed by the score stage.
type ScoreStore interface {
	ListPapersForScoring(ctx context.Context) ([]*model.Paper, error)
	UpdateStableScoresBatch(ctx context.Context, updates []model.StableScoreUpdate) error
}

// RunScoreStage recalculates and stores stable paper scores.
func RunScoreStage(ctx context.Context, cfg *Config, store ScoreStore) {
	papers, err := store.ListPapersForScoring(ctx)
	if err != nil || len(papers) == 0 {
		return
	}
	slog.Info("pipeline: updating stable scores", "count", len(papers))

	stats := ranker.BuildStats(papers)
	updates := make([]model.StableScoreUpdate, 0, len(papers))
	for _, p := range papers {
		scoreCitations, scoreVenue, scoreAuthor, scoreStatic := ranker.Static(p, stats, cfg.Weights)
		updates = append(updates, model.StableScoreUpdate{
			PaperID:        p.ID,
			ScoreCitations: scoreCitations,
			ScoreVenue:     scoreVenue,
			ScoreAuthor:    scoreAuthor,
			ScoreStatic:    scoreStatic,
		})
	}

	if err := store.UpdateStableScoresBatch(ctx, updates); err != nil {
		slog.Warn("pipeline: updateStableScores failed", "count", len(updates), "err", err)
	}
}
