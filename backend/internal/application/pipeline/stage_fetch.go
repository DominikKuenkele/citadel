package pipeline

import (
	"context"
	"fmt"
	"log/slog"
	"sync"

	"github.com/dominikkuenkele/citadel/backend/internal/model"
)

// PaperBatchFetcher fetches papers from one source.
type PaperBatchFetcher func(ctx context.Context, cfg *Config) ([]*model.PaperData, error)

// PaperInserter persists fetched papers and returns number of inserted records.
type PaperInserter func(ctx context.Context, papers []*model.PaperData) (int, error)

// RunFetchStage fetches papers from arXiv + ACL and inserts newly discovered papers.
func RunFetchStage(
	ctx context.Context,
	cfg *Config,
	fetchArxiv PaperBatchFetcher,
	fetchACL PaperBatchFetcher,
	insert PaperInserter,
) (int, error) {
	var wg sync.WaitGroup
	var arxivPapers []*model.PaperData
	var aclPapers []*model.PaperData

	wg.Add(2)
	go func() {
		defer wg.Done()
		papers, err := fetchArxiv(ctx, cfg)
		if err != nil {
			slog.Error("pipeline: arXiv fetch failed", "err", err)
			return
		}
		slog.Info("pipeline: arXiv fetch done", "count", len(papers))
		arxivPapers = papers
	}()

	go func() {
		defer wg.Done()
		papers, err := fetchACL(ctx, cfg)
		if err != nil {
			slog.Error("pipeline: ACL fetch failed", "err", err)
			return
		}
		slog.Info("pipeline: ACL fetch done", "count", len(papers))
		aclPapers = papers
	}()

	wg.Wait()

	all := append(arxivPapers, aclPapers...)
	n, err := insert(ctx, all)
	if err != nil {
		return n, fmt.Errorf("pipeline insertNew: %w", err)
	}
	slog.Info("pipeline: inserted new papers", "fetched", len(all), "inserted", n)
	return n, nil
}
