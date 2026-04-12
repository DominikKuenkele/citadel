package pipeline

import (
	"context"
	"fmt"
	"log/slog"
	"time"

	"github.com/dominikkuenkele/citadel/backend/internal/model"
)

// EmbedStore is the paper-store subset needed by the embed stage.
type EmbedStore interface {
	QueryPendingEmbed(ctx context.Context, limit int, exclude []string) ([]*model.Paper, error)
	MarkEmbedFailed(ctx context.Context, paperID, reason string, now time.Time) error
	ApplyEmbedding(ctx context.Context, paperID string, blob []byte, now time.Time) error
}

// TextEmbedder is the embedder-client boundary used by the application layer.
type TextEmbedder interface {
	EmbedTexts(ctx context.Context, texts []string) ([][]byte, error)
}

// EmbedStageResult contains embedding stage execution outcome.
type EmbedStageResult struct {
	HasMore bool
}

// RunEmbedStage executes one embedding batch.
func RunEmbedStage(ctx context.Context, cfg *Config, store EmbedStore, embedder TextEmbedder) (EmbedStageResult, error) {
	papers, err := store.QueryPendingEmbed(ctx, cfg.EmbedBatchSize, nil)
	if err != nil {
		return EmbedStageResult{}, err
	}
	if len(papers) == 0 {
		slog.Info("pipeline: nothing to embed")
		return EmbedStageResult{}, nil
	}

	slog.Info("pipeline: embedding papers", "count", len(papers))
	texts := make([]string, 0, len(papers))
	for _, p := range papers {
		texts = append(texts, buildEmbedText(p))
	}

	embeddings, err := embedder.EmbedTexts(ctx, texts)
	if err != nil {
		return EmbedStageResult{}, fmt.Errorf("embedder gRPC: %w", err)
	}

	now := time.Now().UTC()
	for i, p := range papers {
		if i >= len(embeddings) || len(embeddings[i]) == 0 {
			_ = store.MarkEmbedFailed(ctx, p.ID, "empty embedding returned", now)
			continue
		}
		if err := store.ApplyEmbedding(ctx, p.ID, embeddings[i], now); err != nil {
			slog.Warn("pipeline: applyEmbedding failed", "id", p.ID, "err", err)
		}
	}

	return EmbedStageResult{HasMore: len(papers) >= cfg.EmbedBatchSize}, nil
}

func buildEmbedText(p *model.Paper) string {
	if p.Abstract != nil && *p.Abstract != "" {
		return p.Title + " " + *p.Abstract
	}
	return p.Title
}
