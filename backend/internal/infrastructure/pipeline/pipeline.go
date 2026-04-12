// Package pipeline implements the paper enrichment and embedding workers.
//
// State transitions (tracked via papers.pipeline_state):
//
//	(new paper) → new → embedded → enriched
//	                            ↓
//	                      failed_enrich
//
// Workers provides orchestration methods invoked by the scheduler.
package pipeline

import (
	"context"
	"fmt"
	"log/slog"
	"sort"
	"time"

	"connectrpc.com/connect"
	pcv1 "github.com/dominikkuenkele/citadel/backend/gen/papercrawler/v1"
	pcconnect "github.com/dominikkuenkele/citadel/backend/gen/papercrawler/v1/papercrawlerv1connect"
	apppipeline "github.com/dominikkuenkele/citadel/backend/internal/application/pipeline"
	"github.com/dominikkuenkele/citadel/backend/internal/infrastructure/crawler/arxiv"
	"github.com/dominikkuenkele/citadel/backend/internal/infrastructure/crawler/openalex"
	"github.com/dominikkuenkele/citadel/backend/internal/infrastructure/db"
	"github.com/dominikkuenkele/citadel/backend/internal/model"
)

func clampSec(v, def int) time.Duration {
	if v <= 0 {
		v = def
	}
	return time.Duration(v) * time.Second
}

// Workers is the dependency container for pipeline stage methods.
type Workers struct {
	Papers   db.PaperStore
	Settings db.SettingsStore
	ACLState db.ACLStateStore
	OA       *openalex.Client
	Embedder pcconnect.EmbedderServiceClient
	ACL      pcconnect.ACLServiceClient
}

// FetchAndInsert fetches papers from arXiv and ACL and inserts new ones.
// Returns the count of newly inserted papers.
func (w *Workers) FetchAndInsert(ctx context.Context) (int, error) {
	cfg := apppipeline.LoadConfig(ctx, w.Settings)
	return apppipeline.RunFetchStage(ctx, cfg, w.fetchArxiv, w.fetchACL, w.insertNew)
}

// BackfillArxiv performs a full paginated fetch across configured arXiv categories.
// It is intended for manual one-off historical backfills.
func (w *Workers) BackfillArxiv(ctx context.Context) (int, error) {
	cfg := apppipeline.LoadConfig(ctx, w.Settings)
	if len(cfg.ArxivCategories) == 0 {
		return 0, nil
	}

	const maxPagesPerCategory = 10000
	pageSize := arxiv.DefaultBackfillPageSize()
	insertedTotal := 0

	for _, category := range cfg.ArxivCategories {
		for page := 0; page < maxPagesPerCategory; page++ {
			start := page * pageSize
			batch, err := arxiv.FetchCategoryPage(ctx, category, start, pageSize)
			if err != nil {
				return insertedTotal, fmt.Errorf("arxiv backfill fetch %s start=%d: %w", category, start, err)
			}
			if len(batch) == 0 {
				break
			}

			inserted, err := w.insertNew(ctx, batch)
			if err != nil {
				return insertedTotal, fmt.Errorf("arxiv backfill insert %s start=%d: %w", category, start, err)
			}
			insertedTotal += inserted

			slog.Info("pipeline: arXiv backfill page complete",
				"category", category,
				"start", start,
				"fetched", len(batch),
				"inserted", inserted,
			)

			if len(batch) < pageSize {
				break
			}
		}
	}

	return insertedTotal, nil
}

// BackfillACL performs a full reload across all ACL collections.
// It is intended for manual one-off historical backfills.
func (w *Workers) BackfillACL(ctx context.Context) (int, error) {
	refreshResp, err := w.ACL.ListChangedCollections(ctx, connect.NewRequest(&pcv1.ListChangedACLCollectionsRequest{
		VenueScores:   map[string]float32{},
		RefreshSource: true,
	}))
	if err != nil {
		return 0, fmt.Errorf("ACL refresh source for backfill: %w", err)
	}

	listResp, err := w.ACL.ListCollections(ctx, connect.NewRequest(&pcv1.ListACLCollectionsRequest{
		VenueScores: map[string]float32{},
	}))
	if err != nil {
		return 0, fmt.Errorf("ACL list collections for backfill: %w", err)
	}

	toPaperData := func(src []*pcv1.ACLPaper) []*model.PaperData {
		papers := make([]*model.PaperData, 0, len(src))
		for _, p := range src {
			pd := &model.PaperData{
				ID:             p.Id,
				Title:          p.Title,
				DatePrecision:  p.DatePrecision,
				VenueTier:      float64(p.VenueTier),
				IsPeerReviewed: p.IsPeerReviewed,
				URL:            p.Url,
			}
			if p.Abstract != nil {
				pd.Abstract = p.Abstract
			}
			if p.Authors != nil {
				pd.Authors = p.Authors
			}
			if p.Doi != nil {
				pd.DOI = p.Doi
			}
			if p.Venue != nil {
				pd.Venue = p.Venue
				pd.VenueNormalized = p.VenueNormalized
			}
			if p.PublishedDate != nil {
				t := p.PublishedDate.AsTime()
				pd.PublishedDate = &t
			}
			papers = append(papers, pd)
		}
		return papers
	}

	insertedTotal := 0
	loadedIDs := make([]string, 0, len(listResp.Msg.Collections))

	for _, collection := range listResp.Msg.Collections {
		resp, fetchErr := w.ACL.FetchCollection(ctx, connect.NewRequest(&pcv1.FetchACLCollectionRequest{
			CollectionId: collection.Id,
			VenueScores:  map[string]float32{},
			MaxPapers:    0,
		}))
		if fetchErr != nil {
			slog.Error("pipeline: ACL backfill collection fetch failed", "collection", collection.Id, "err", fetchErr)
			continue
		}

		batch := toPaperData(resp.Msg.Papers)
		inserted, insertErr := w.insertNew(ctx, batch)
		if insertErr != nil {
			return insertedTotal, fmt.Errorf("ACL backfill insert %s: %w", collection.Id, insertErr)
		}
		insertedTotal += inserted
		loadedIDs = append(loadedIDs, collection.Id)

		slog.Info("pipeline: ACL backfill collection complete",
			"collection", collection.Id,
			"fetched", len(batch),
			"inserted", inserted,
		)
	}

	sort.Strings(loadedIDs)
	if err := w.ACLState.ReplaceACLCollectionState(ctx, loadedIDs, nil); err != nil {
		return insertedTotal, fmt.Errorf("ACL backfill persist state: %w", err)
	}

	revision := ""
	if refreshResp.Msg.SourceRevision != nil {
		revision = refreshResp.Msg.GetSourceRevision()
	} else if listResp.Msg.SourceRevision != nil {
		revision = listResp.Msg.GetSourceRevision()
	}
	if revision != "" {
		if err := w.ACLState.SetACLSourceRevision(ctx, revision); err != nil {
			return insertedTotal, fmt.Errorf("ACL backfill persist revision: %w", err)
		}
	}

	return insertedTotal, nil
}

func (w *Workers) CrawlInterval(ctx context.Context) time.Duration {
	cfg := apppipeline.LoadConfig(ctx, w.Settings)
	return clampSec(cfg.CrawlIntervalSec, 60)
}

func (w *Workers) EnrichInterval(ctx context.Context) time.Duration {
	cfg := apppipeline.LoadConfig(ctx, w.Settings)
	return clampSec(cfg.EnrichIntervalSec, 30)
}

func (w *Workers) EmbedInterval(ctx context.Context) time.Duration {
	cfg := apppipeline.LoadConfig(ctx, w.Settings)
	return clampSec(cfg.EmbedIntervalSec, 30)
}

// StageEnrich enriches a batch of embedded papers via OpenAlex.
// Returns (count enriched, hasMore, error) where hasMore indicates there may
// be additional embedded papers waiting.
func (w *Workers) StageEnrich(ctx context.Context) (int, bool, error) {
	cfg := apppipeline.LoadConfig(ctx, w.Settings)
	res, err := apppipeline.RunEnrichStage(ctx, cfg, w.Papers, w.OA)
	if err != nil {
		return 0, false, err
	}
	return res.Enriched, res.HasMore, nil
}

// StageEmbed embeds a batch of new papers.
// Returns (hasMore, error) where hasMore indicates there may be additional
// new papers waiting.
func (w *Workers) StageEmbed(ctx context.Context) (bool, error) {
	cfg := apppipeline.LoadConfig(ctx, w.Settings)
	res, err := apppipeline.RunEmbedStage(ctx, cfg, w.Papers, w)
	if err != nil {
		return false, err
	}
	return res.HasMore, nil
}

// RefreshStale re-enriches papers whose citation data is stale.
func (w *Workers) RefreshStale(ctx context.Context) {
	cfg := apppipeline.LoadConfig(ctx, w.Settings)
	apppipeline.RunRefreshStage(ctx, cfg, w.Papers, w.OA)
}

// UpdateScores recalculates stable scores for all papers.
func (w *Workers) UpdateScores(ctx context.Context) {
	cfg := apppipeline.LoadConfig(ctx, w.Settings)
	apppipeline.RunScoreStage(ctx, cfg, w.Papers)
}

// ── Fetch helpers ─────────────────────────────────────────────────────────────

func (w *Workers) fetchArxiv(ctx context.Context, cfg *apppipeline.Config) ([]*model.PaperData, error) {
	if len(cfg.ArxivCategories) == 0 {
		return nil, nil
	}
	return arxiv.Fetch(ctx, cfg.ArxivCategories)
}

func (w *Workers) fetchACL(ctx context.Context, cfg *apppipeline.Config) ([]*model.PaperData, error) {
	if len(cfg.ACLVenueScores) == 0 {
		return nil, nil
	}

	makeVenueScores := func() map[string]float32 {
		m := make(map[string]float32, len(cfg.ACLVenueScores))
		for k, v := range cfg.ACLVenueScores {
			m[k] = v
		}
		return m
	}

	toPaperData := func(src []*pcv1.ACLPaper) []*model.PaperData {
		papers := make([]*model.PaperData, 0, len(src))
		for _, p := range src {
			pd := &model.PaperData{
				ID:             p.Id,
				Title:          p.Title,
				DatePrecision:  p.DatePrecision,
				VenueTier:      float64(p.VenueTier),
				IsPeerReviewed: p.IsPeerReviewed,
				URL:            p.Url,
			}
			if p.Abstract != nil {
				pd.Abstract = p.Abstract
			}
			if p.Authors != nil {
				pd.Authors = p.Authors
			}
			if p.Doi != nil {
				pd.DOI = p.Doi
			}
			if p.Venue != nil {
				pd.Venue = p.Venue
				pd.VenueNormalized = p.VenueNormalized
			}
			if p.PublishedDate != nil {
				t := p.PublishedDate.AsTime()
				pd.PublishedDate = &t
			}
			papers = append(papers, pd)
		}
		return papers
	}

	listResp, err := w.ACL.ListCollections(ctx, connect.NewRequest(&pcv1.ListACLCollectionsRequest{
		VenueScores: makeVenueScores(),
	}))
	if err != nil {
		return nil, fmt.Errorf("ACL list collections: %w", err)
	}

	lastRevision, err := w.ACLState.GetACLSourceRevision(ctx)
	if err != nil {
		return nil, fmt.Errorf("ACL get source revision: %w", err)
	}

	changedReq := &pcv1.ListChangedACLCollectionsRequest{
		VenueScores:   makeVenueScores(),
		RefreshSource: true,
	}
	if lastRevision != "" {
		changedReq.SinceRevision = &lastRevision
	}

	changedResp, err := w.ACL.ListChangedCollections(ctx, connect.NewRequest(changedReq))
	if err != nil {
		return nil, fmt.Errorf("ACL list changed collections: %w", err)
	}

	stateRows, err := w.ACLState.ListACLCollectionState(ctx)
	if err != nil {
		return nil, fmt.Errorf("ACL list collection state: %w", err)
	}
	loaded := make(map[string]bool, len(stateRows))
	reloadRequested := make(map[string]bool, len(stateRows))
	for _, state := range stateRows {
		if state.Loaded {
			loaded[state.CollectionID] = true
		}
		if state.ReloadPending {
			reloadRequested[state.CollectionID] = true
		}
	}

	changed := make(map[string]bool, len(changedResp.Msg.Collections))
	for _, c := range changedResp.Msg.Collections {
		changed[c.Id] = true
	}

	targets := make([]*pcv1.ACLCollection, 0)
	for _, c := range listResp.Msg.Collections {
		if !loaded[c.Id] || changed[c.Id] || reloadRequested[c.Id] {
			targets = append(targets, c)
		}
	}
	sort.Slice(targets, func(i, j int) bool {
		if targets[i].Year == targets[j].Year {
			return targets[i].Id < targets[j].Id
		}
		return targets[i].Year < targets[j].Year
	})

	total := make([]*model.PaperData, 0)
	for _, target := range targets {
		resp, fetchErr := w.ACL.FetchCollection(ctx, connect.NewRequest(&pcv1.FetchACLCollectionRequest{
			CollectionId: target.Id,
			VenueScores:  makeVenueScores(),
			MaxPapers:    0,
		}))
		if fetchErr != nil {
			slog.Error("pipeline: ACL collection fetch failed", "collection", target.Id, "err", fetchErr)
			continue
		}

		batch := toPaperData(resp.Msg.Papers)
		total = append(total, batch...)
		loaded[target.Id] = true
		delete(reloadRequested, target.Id)
		slog.Info("pipeline: ACL collection synced", "collection", target.Id, "fetched", len(batch))
	}

	updatedLoaded := make([]string, 0, len(loaded))
	for id := range loaded {
		updatedLoaded = append(updatedLoaded, id)
	}
	sort.Strings(updatedLoaded)
	updatedReload := make([]string, 0, len(reloadRequested))
	for id := range reloadRequested {
		updatedReload = append(updatedReload, id)
	}
	sort.Strings(updatedReload)
	if setErr := w.ACLState.ReplaceACLCollectionState(ctx, updatedLoaded, updatedReload); setErr != nil {
		slog.Warn("pipeline: failed to persist ACL collection state", "err", setErr)
	}

	revision := ""
	if changedResp.Msg.SourceRevision != nil {
		revision = changedResp.Msg.GetSourceRevision()
	} else if listResp.Msg.SourceRevision != nil {
		revision = listResp.Msg.GetSourceRevision()
	}
	if revision != "" {
		if setErr := w.ACLState.SetACLSourceRevision(ctx, revision); setErr != nil {
			slog.Warn("pipeline: failed to persist ACL source revision", "err", setErr)
		}
	}

	slog.Info("pipeline: ACL collections sync complete", "targets", len(targets), "fetched", len(total))
	return total, nil
}

// ── Insert new papers ─────────────────────────────────────────────────────────

func (w *Workers) insertNew(ctx context.Context, papers []*model.PaperData) (int, error) {
	if len(papers) == 0 {
		return 0, nil
	}

	inserted, err := w.Papers.InsertPapers(ctx, papers)
	if err != nil {
		return 0, err
	}
	return inserted, nil
}

// EmbedTexts adapts the gRPC embedder client to the application TextEmbedder boundary.
func (w *Workers) EmbedTexts(ctx context.Context, texts []string) ([][]byte, error) {
	resp, err := w.Embedder.Embed(ctx, connect.NewRequest(&pcv1.EmbedRequest{Texts: texts}))
	if err != nil {
		return nil, err
	}
	return resp.Msg.Embeddings, nil
}
