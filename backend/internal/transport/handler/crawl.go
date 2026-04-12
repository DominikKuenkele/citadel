package handler

import (
	"context"
	"fmt"
	"sort"
	"strings"

	"connectrpc.com/connect"
	pcv1 "github.com/dominikkuenkele/citadel/backend/gen/papercrawler/v1"
	pcconnect "github.com/dominikkuenkele/citadel/backend/gen/papercrawler/v1/papercrawlerv1connect"
	featuresettings "github.com/dominikkuenkele/citadel/backend/internal/features/settings"
	crawlservice "github.com/dominikkuenkele/citadel/backend/internal/features/settings/crawl"
	"github.com/dominikkuenkele/citadel/backend/internal/infrastructure/db"
	"github.com/dominikkuenkele/citadel/backend/internal/model"
)

// CrawlHandler implements CrawlServiceHandler.
type CrawlHandler struct {
	pcconnect.UnimplementedCrawlServiceHandler
	Scheduler  featuresettings.CrawlScheduler
	Repository featuresettings.CommandRepository
	Reader     featuresettings.QueryRepository
	Papers     db.PaperStore
	ACLState   db.ACLStateStore
	ACL        pcconnect.ACLServiceClient
}

func (h *CrawlHandler) TriggerCrawl(
	ctx context.Context,
	req *connect.Request[pcv1.TriggerCrawlRequest],
) (*connect.Response[pcv1.TriggerCrawlResponse], error) {
	if req.Msg.ArxivBackfill {
		started := h.Scheduler.RunArxivBackfillNow(ctx)
		msg := "arXiv backfill started"
		if !started {
			msg = "crawl/backfill already running"
		}
		return connect.NewResponse(&pcv1.TriggerCrawlResponse{
			Started:       started,
			Message:       msg,
			ArxivBackfill: true,
			AclBackfill:   false,
		}), nil
	}

	if req.Msg.AclBackfill {
		started := h.Scheduler.RunACLBackfillNow(ctx)
		msg := "ACL backfill started"
		if !started {
			msg = "crawl/backfill already running"
		}
		return connect.NewResponse(&pcv1.TriggerCrawlResponse{
			Started:       started,
			Message:       msg,
			ArxivBackfill: false,
			AclBackfill:   true,
		}), nil
	}

	cmd := &crawlservice.TriggerCrawlCommand{Scheduler: h.Scheduler}
	result := cmd.Execute(ctx)
	return connect.NewResponse(&pcv1.TriggerCrawlResponse{
		Started:       result.Started,
		Message:       result.Message,
		ArxivBackfill: false,
		AclBackfill:   false,
	}), nil
}

func (h *CrawlHandler) GetCrawlStatus(
	ctx context.Context,
	req *connect.Request[pcv1.GetCrawlStatusRequest],
) (*connect.Response[pcv1.GetCrawlStatusResponse], error) {
	query := &crawlservice.GetCrawlStatusQuery{Scheduler: h.Scheduler}
	status := query.Execute(ctx)
	return connect.NewResponse(&pcv1.GetCrawlStatusResponse{Running: status.Running}), nil
}

func (h *CrawlHandler) ReloadACLCollection(
	ctx context.Context,
	req *connect.Request[pcv1.ReloadACLCollectionCommandRequest],
) (*connect.Response[pcv1.ReloadACLCollectionCommandResponse], error) {
	id := strings.TrimSpace(req.Msg.CollectionId)
	if id == "" {
		return connect.NewResponse(&pcv1.ReloadACLCollectionCommandResponse{
			Accepted: false,
			Message:  "collection_id is required",
		}), nil
	}

	if req.Msg.TriggerNow {
		inserted, fetched, err := h.reloadACLCollectionNow(ctx, id)
		if err != nil {
			if connect.CodeOf(err) == connect.CodeNotFound {
				if resolvedID, exists, lookupErr := h.findLiveACLCollectionID(ctx, id); lookupErr == nil && exists {
					return connect.NewResponse(&pcv1.ReloadACLCollectionCommandResponse{
						Accepted: false,
						Message:  fmt.Sprintf("reload returned not_found unexpectedly; live ACL list still contains collection as %q", resolvedID),
					}), nil
				}
				return connect.NewResponse(&pcv1.ReloadACLCollectionCommandResponse{
					Accepted: false,
					Message:  "collection not found in ACL source (state kept; use refresh to reconcile)",
				}), nil
			}
			return connect.NewResponse(&pcv1.ReloadACLCollectionCommandResponse{
				Accepted: false,
				Message:  fmt.Sprintf("failed to reload collection immediately: %v", err),
			}), nil
		}
		return connect.NewResponse(&pcv1.ReloadACLCollectionCommandResponse{
			Accepted: true,
			Message:  fmt.Sprintf("collection reloaded now (fetched=%d inserted=%d)", fetched, inserted),
		}), nil
	}

	cmd := &crawlservice.ReloadACLCollectionCommand{
		CollectionID: id,
		TriggerNow:   req.Msg.TriggerNow,
		Scheduler:    h.Scheduler,
		Repository:   h.Repository,
	}
	result := cmd.Execute(ctx)
	return connect.NewResponse(&pcv1.ReloadACLCollectionCommandResponse{
		Accepted: result.Accepted,
		Message:  result.Message,
	}), nil
}

func (h *CrawlHandler) reloadACLCollectionNow(ctx context.Context, collectionID string) (inserted int, fetched int, err error) {
	venueScores := h.Reader.GetSettingFloat32Map(ctx, "acl_venue_scores", map[string]float32{})
	liveID := collectionID
	if resolvedID, exists, lookupErr := h.findLiveACLCollectionID(ctx, collectionID); lookupErr == nil && exists {
		liveID = resolvedID
	}

	reloadResp, err := h.ACL.ReloadCollection(ctx, connect.NewRequest(&pcv1.ReloadACLCollectionRequest{
		CollectionId:  liveID,
		VenueScores:   venueScores,
		MaxPapers:     0,
		RefreshSource: false,
	}))
	if err != nil {
		return 0, 0, err
	}

	papers := make([]*model.PaperData, 0, len(reloadResp.Msg.Papers))
	for _, p := range reloadResp.Msg.Papers {
		pd := &model.PaperData{
			ID:             p.Id,
			Title:          p.Title,
			DatePrecision:  p.DatePrecision,
			VenueTier:      p.VenueTier,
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

	inserted, err = h.Papers.InsertPapers(ctx, papers)
	if err != nil {
		return 0, len(papers), err
	}

	stateRows, err := h.ACLState.ListACLCollectionState(ctx)
	if err != nil {
		return inserted, len(papers), err
	}
	loaded := make(map[string]bool, len(stateRows)+1)
	reload := make(map[string]bool, len(stateRows))
	for _, state := range stateRows {
		if state.Loaded {
			loaded[state.CollectionID] = true
		}
		if state.ReloadPending {
			reload[state.CollectionID] = true
		}
	}
	loaded[liveID] = true
	delete(reload, liveID)

	loadedIDs := make([]string, 0, len(loaded))
	for id := range loaded {
		loadedIDs = append(loadedIDs, id)
	}
	reloadIDs := make([]string, 0, len(reload))
	for id := range reload {
		reloadIDs = append(reloadIDs, id)
	}
	sort.Strings(loadedIDs)
	sort.Strings(reloadIDs)
	if err := h.ACLState.ReplaceACLCollectionState(ctx, loadedIDs, reloadIDs); err != nil {
		return inserted, len(papers), err
	}

	if reloadResp.Msg.SourceRevision != nil {
		rev := reloadResp.Msg.GetSourceRevision()
		if rev != "" {
			if err := h.ACLState.SetACLSourceRevision(ctx, rev); err != nil {
				return inserted, len(papers), err
			}
		}
	}

	return inserted, len(papers), nil
}

func (h *CrawlHandler) findLiveACLCollectionID(ctx context.Context, collectionID string) (string, bool, error) {
	listResp, err := h.ACL.ListCollections(ctx, connect.NewRequest(&pcv1.ListACLCollectionsRequest{
		VenueScores: map[string]float32{},
	}))
	if err != nil {
		return "", false, err
	}

	target := strings.TrimSpace(collectionID)
	for _, c := range listResp.Msg.Collections {
		if c.Id == target {
			return c.Id, true, nil
		}
		if strings.EqualFold(c.Id, target) {
			return c.Id, true, nil
		}
	}
	return "", false, nil
}

func (h *CrawlHandler) ListACLCollectionsStatus(
	ctx context.Context,
	req *connect.Request[pcv1.ListACLCollectionsStatusRequest],
) (*connect.Response[pcv1.ListACLCollectionsStatusResponse], error) {
	stateRows, stateErr := h.Reader.ListACLCollectionState(ctx)
	if stateErr != nil {
		return nil, connect.NewError(connect.CodeInternal, stateErr)
	}

	loadedSet := map[string]bool{}
	reloadSet := map[string]bool{}
	for _, state := range stateRows {
		loadedSet[state.CollectionID] = state.Loaded
		reloadSet[state.CollectionID] = state.ReloadPending
	}

	// Status endpoint should show the full ACL catalog, not only configured venue subsets.
	venueScores := map[string]float32{}
	listResp, err := h.ACL.ListCollections(ctx, connect.NewRequest(&pcv1.ListACLCollectionsRequest{
		VenueScores: venueScores,
	}))
	if err != nil {
		// degraded mode: keep serving DB-backed state rows
		listResp = connect.NewResponse(&pcv1.ListACLCollectionsResponse{})
	}

	lastRevision := ""
	if rev, revErr := h.Reader.GetACLSourceRevision(ctx); revErr == nil {
		lastRevision = rev
	}

	changedReq := &pcv1.ListChangedACLCollectionsRequest{VenueScores: venueScores, RefreshSource: false}
	if lastRevision != "" {
		changedReq.SinceRevision = &lastRevision
	}
	changedResp, err := h.ACL.ListChangedCollections(ctx, connect.NewRequest(changedReq))
	if err != nil {
		// degraded mode: serve list without changed marks
		changedResp = connect.NewResponse(&pcv1.ListChangedACLCollectionsResponse{})
	}

	changedSet := map[string]bool{}
	for _, c := range changedResp.Msg.Collections {
		changedSet[c.Id] = true
	}

	out := make([]*pcv1.ACLCollectionStatus, 0, len(listResp.Msg.Collections)+len(stateRows))
	seen := make(map[string]bool, len(listResp.Msg.Collections)+len(stateRows))
	for _, c := range listResp.Msg.Collections {
		seen[c.Id] = true
		out = append(out, &pcv1.ACLCollectionStatus{
			Id:           c.Id,
			Year:         c.Year,
			VenueSlug:    c.VenueSlug,
			VenueDisplay: c.VenueDisplay,
			PaperCount:   c.PaperCount,
			Loaded:       loadedSet[c.Id],
			QueuedReload: reloadSet[c.Id],
			Changed:      changedSet[c.Id],
		})
	}
	for _, state := range stateRows {
		if seen[state.CollectionID] {
			continue
		}
		out = append(out, &pcv1.ACLCollectionStatus{
			Id:           state.CollectionID,
			Loaded:       state.Loaded,
			QueuedReload: state.ReloadPending,
		})
	}
	sort.Slice(out, func(i, j int) bool {
		if out[i].Year == 0 && out[j].Year != 0 {
			return false
		}
		if out[i].Year != 0 && out[j].Year == 0 {
			return true
		}
		if out[i].Year == out[j].Year {
			return out[i].Id < out[j].Id
		}
		return out[i].Year > out[j].Year
	})

	resp := &pcv1.ListACLCollectionsStatusResponse{Collections: out}
	if listResp.Msg.SourceRevision != nil {
		rev := listResp.Msg.GetSourceRevision()
		resp.SourceRevision = &rev
	}
	return connect.NewResponse(resp), nil
}
