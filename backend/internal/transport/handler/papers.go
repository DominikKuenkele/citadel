// Package handler implements the Connect RPC handlers.
package handler

import (
	"context"
	"fmt"
	"log/slog"
	"strings"
	"time"

	"connectrpc.com/connect"
	pcv1 "github.com/dominikkuenkele/citadel/backend/gen/papercrawler/v1"
	pcconnect "github.com/dominikkuenkele/citadel/backend/gen/papercrawler/v1/papercrawlerv1connect"
	featurespapers "github.com/dominikkuenkele/citadel/backend/internal/features/papers"
	"github.com/dominikkuenkele/citadel/backend/internal/features/papers/commands"
	papersqueries "github.com/dominikkuenkele/citadel/backend/internal/features/papers/queries"
	"github.com/dominikkuenkele/citadel/backend/internal/model"
	"google.golang.org/protobuf/types/known/timestamppb"
)

// PaperHandler implements PaperServiceHandler.
type PaperHandler struct {
	pcconnect.UnimplementedPaperServiceHandler
	Papers   featurespapers.QueryStore
	Commands featurespapers.CommandStore
	Settings featurespapers.SettingsReader
	Embedder featurespapers.TextEmbedder
}

// ── List / Search ─────────────────────────────────────────────────────────────

func (h *PaperHandler) ListPapers(
	ctx context.Context,
	req *connect.Request[pcv1.ListPapersRequest],
) (*connect.Response[pcv1.PaperListResponse], error) {
	r := req.Msg
	minScore := 0.0
	if r.MinScore != nil {
		minScore = *r.MinScore
	}
	q := ""
	if r.Q != nil {
		q = *r.Q
	}

	query := &papersqueries.ListQuery{
		Q:                q,
		ClusterID:        r.GetClusterId(),
		Page:             int(r.Page),
		PageSize:         int(r.PageSize),
		PeerReviewedOnly: r.PeerReviewedOnly,
		IncludeHidden:    r.IncludeHidden,
		StarredOnly:      r.StarredOnly,
		MinScore:         minScore,
		SortBy:           r.SortBy,
		SortDir:          r.SortDir,
		DateFrom:         tsToTimePtr(r.DateFrom),
		DateTo:           tsToTimePtr(r.DateTo),
		Venues:           r.Venues,
		Authors:          r.Authors,
		Store:            h.Papers,
		SettingsReader:   h.Settings,
		Embedder:         h.Embedder,
	}

	result, err := query.Execute(ctx)
	if err != nil {
		slog.Error("ListPapers failed", "err", err, "q", q, "page", r.Page, "pageSize", r.PageSize)
		return nil, connect.NewError(connect.CodeInternal, err)
	}

	proto := make([]*pcv1.Paper, len(result.Papers))
	for i, view := range result.Papers {
		proto[i] = paperToProto(view.Paper, view.Total, view.Recency, view.Velocity)
	}

	return connect.NewResponse(&pcv1.PaperListResponse{
		Total:    int32(result.Total),
		Page:     int32(result.Page),
		PageSize: int32(result.PageSize),
		Papers:   proto,
	}), nil
}

// ListBookmarks returns all bookmarked papers.
func (h *PaperHandler) ListBookmarks(
	ctx context.Context,
	req *connect.Request[pcv1.ListPapersRequest],
) (*connect.Response[pcv1.PaperListResponse], error) {
	query := &papersqueries.ListBookmarksQuery{Store: h.Papers}
	list, err := query.Execute(ctx)
	if err != nil {
		return nil, connect.NewError(connect.CodeInternal, err)
	}
	proto := make([]*pcv1.Paper, len(list))
	for i, p := range list {
		proto[i] = paperToProto(p, p.ScoreStatic, 0, 0)
	}
	return connect.NewResponse(&pcv1.PaperListResponse{
		Total:    int32(len(proto)),
		Page:     1,
		PageSize: int32(len(proto)),
		Papers:   proto,
	}), nil
}

// ListNotDone returns papers not in enriched pipeline state.
func (h *PaperHandler) ListNotDone(
	ctx context.Context,
	req *connect.Request[pcv1.ListNotDoneRequest],
) (*connect.Response[pcv1.PaperListResponse], error) {
	query := &papersqueries.ListNotDoneQuery{
		Page:          int(req.Msg.Page),
		PageSize:      int(req.Msg.PageSize),
		IncludeHidden: req.Msg.IncludeHidden,
		Store:         h.Papers,
	}
	result, err := query.Execute(ctx)
	if err != nil {
		slog.Error("ListNotDone failed", "err", err, "page", req.Msg.Page, "pageSize", req.Msg.PageSize)
		return nil, connect.NewError(connect.CodeInternal, err)
	}

	proto := make([]*pcv1.Paper, len(result.Papers))
	for i, p := range result.Papers {
		proto[i] = paperToProto(p, p.ScoreStatic, 0, 0)
	}

	return connect.NewResponse(&pcv1.PaperListResponse{
		Total:    int32(result.Total),
		Page:     int32(result.Page),
		PageSize: int32(result.PageSize),
		Papers:   proto,
	}), nil
}

// GetPaper returns a single paper by ID.
func (h *PaperHandler) GetPaper(
	ctx context.Context,
	req *connect.Request[pcv1.GetPaperRequest],
) (*connect.Response[pcv1.Paper], error) {
	query := &papersqueries.GetPaperQuery{
		PaperID: req.Msg.PaperId,
		Store:   h.Papers,
	}
	p, err := query.Execute(ctx)
	if err != nil {
		return nil, connect.NewError(connect.CodeInternal, err)
	}
	if p == nil {
		return nil, connect.NewError(connect.CodeNotFound, fmt.Errorf("paper %q not found", req.Msg.PaperId))
	}
	return connect.NewResponse(paperToProto(p, p.ScoreStatic, 0, 0)), nil
}

// GetBibtex generates a BibTeX entry for the given paper.
func (h *PaperHandler) GetBibtex(
	ctx context.Context,
	req *connect.Request[pcv1.GetBibtexRequest],
) (*connect.Response[pcv1.GetBibtexResponse], error) {
	query := &papersqueries.GetPaperQuery{
		PaperID: req.Msg.PaperId,
		Store:   h.Papers,
	}
	p, err := query.Execute(ctx)
	if err != nil || p == nil {
		return nil, connect.NewError(connect.CodeNotFound, fmt.Errorf("paper not found"))
	}
	bib := buildBibtex(p)
	return connect.NewResponse(&pcv1.GetBibtexResponse{Bibtex: bib}), nil
}

// GetSimilarPapers returns the N most similar papers by embedding cosine similarity.
func (h *PaperHandler) GetSimilarPapers(
	ctx context.Context,
	req *connect.Request[pcv1.GetSimilarRequest],
) (*connect.Response[pcv1.GetSimilarResponse], error) {
	query := &papersqueries.GetSimilarQuery{
		PaperID: req.Msg.PaperId,
		N:       int(req.Msg.N),
		Store:   h.Papers,
	}
	similarPapers, err := query.Execute(ctx)
	if err != nil {
		return nil, connect.NewError(connect.CodeInternal, err)
	}
	proto := make([]*pcv1.Paper, len(similarPapers))
	for i, p := range similarPapers {
		proto[i] = paperToProto(p, p.ScoreStatic, 0, 0)
	}
	return connect.NewResponse(&pcv1.GetSimilarResponse{Papers: proto}), nil
}

// ── Toggle actions ────────────────────────────────────────────────────────────

func (h *PaperHandler) ToggleBookmark(
	ctx context.Context,
	req *connect.Request[pcv1.TogglePaperRequest],
) (*connect.Response[pcv1.TogglePaperResponse], error) {
	cmd := &commands.ToggleBookmarkCommand{
		PaperID: req.Msg.PaperId,
		Store:   h.Commands,
	}
	p, err := cmd.Execute(ctx)
	if err != nil || p == nil {
		return nil, connect.NewError(connect.CodeInternal, errOrNotFound(err, req.Msg.PaperId))
	}
	return connect.NewResponse(&pcv1.TogglePaperResponse{Paper: paperToProto(p, p.ScoreStatic, 0, 0)}), nil
}

func (h *PaperHandler) ToggleStar(
	ctx context.Context,
	req *connect.Request[pcv1.TogglePaperRequest],
) (*connect.Response[pcv1.TogglePaperResponse], error) {
	cmd := &commands.ToggleStarCommand{
		PaperID: req.Msg.PaperId,
		Store:   h.Commands,
	}
	p, err := cmd.Execute(ctx)
	if err != nil || p == nil {
		return nil, connect.NewError(connect.CodeInternal, errOrNotFound(err, req.Msg.PaperId))
	}
	return connect.NewResponse(&pcv1.TogglePaperResponse{Paper: paperToProto(p, p.ScoreStatic, 0, 0)}), nil
}

func (h *PaperHandler) ToggleHide(
	ctx context.Context,
	req *connect.Request[pcv1.TogglePaperRequest],
) (*connect.Response[pcv1.TogglePaperResponse], error) {
	cmd := &commands.ToggleHideCommand{
		PaperID: req.Msg.PaperId,
		Store:   h.Commands,
	}
	p, err := cmd.Execute(ctx)
	if err != nil || p == nil {
		return nil, connect.NewError(connect.CodeInternal, errOrNotFound(err, req.Msg.PaperId))
	}
	return connect.NewResponse(&pcv1.TogglePaperResponse{Paper: paperToProto(p, p.ScoreStatic, 0, 0)}), nil
}

func (h *PaperHandler) MarkRead(
	ctx context.Context,
	req *connect.Request[pcv1.TogglePaperRequest],
) (*connect.Response[pcv1.TogglePaperResponse], error) {
	cmd := &commands.MarkReadCommand{
		PaperID: req.Msg.PaperId,
		Store:   h.Commands,
	}
	p, err := cmd.Execute(ctx)
	if err != nil || p == nil {
		return nil, connect.NewError(connect.CodeInternal, errOrNotFound(err, req.Msg.PaperId))
	}
	return connect.NewResponse(&pcv1.TogglePaperResponse{Paper: paperToProto(p, p.ScoreStatic, 0, 0)}), nil
}

func (h *PaperHandler) SearchVenues(
	ctx context.Context,
	req *connect.Request[pcv1.SearchVenuesRequest],
) (*connect.Response[pcv1.SearchVenuesResponse], error) {
	limit := int(req.Msg.Limit)
	venues, err := h.Papers.SearchVenues(ctx, req.Msg.Q, limit)
	if err != nil {
		return nil, connect.NewError(connect.CodeInternal, err)
	}
	return connect.NewResponse(&pcv1.SearchVenuesResponse{Venues: venues}), nil
}

// ── Model → Proto conversion ──────────────────────────────────────────────────

func tsToTimePtr(ts *timestamppb.Timestamp) *time.Time {
	if ts == nil {
		return nil
	}
	t := ts.AsTime()
	return &t
}

func paperToProto(p *model.Paper, total, recency, velocity float64) *pcv1.Paper {
	pb := &pcv1.Paper{
		Id:                       p.ID,
		Title:                    p.Title,
		Url:                      strVal(p.URL),
		DatePrecision:            p.DatePrecision,
		VenueTier:                p.VenueTier,
		CitationCount:            int32(p.CitationCount),
		InfluentialCitationCount: int32(p.InfluentialCitationCount),
		MaxAuthorHindex:          int32(p.MaxAuthorHindex),
		ScoreKeyword:             p.ScoreKeyword,
		ScoreCitations:           p.ScoreCitations,
		ScoreVenue:               p.ScoreVenue,
		ScoreAuthor:              p.ScoreAuthor,
		ScoreStatic:              p.ScoreStatic,
		ScoreRecency:             recency,
		ScoreVelocity:            velocity,
		ScoreTotal:               total,
		IsPeerReviewed:           p.IsPeerReviewed,
		Bookmarked:               p.Bookmarked,
		Starred:                  p.Starred,
		Hidden:                   p.Hidden,
		VenueTierLabel:           venueTierLabel(p.VenueTier),
	}
	if p.ArxivID != nil {
		pb.ArxivId = p.ArxivID
	}
	if p.DOI != nil {
		pb.Doi = p.DOI
	}
	if p.Abstract != nil {
		pb.Abstract = p.Abstract
	}
	if p.Authors != nil {
		pb.Authors = p.Authors
	}
	if p.PublishedDate != nil {
		pb.PublishedDate = timestamppb.New(*p.PublishedDate)
	}
	if p.Venue != nil {
		pb.Venue = p.Venue
	}
	if p.VenueNormalized != nil {
		pb.VenueNormalized = p.VenueNormalized
	}
	if p.Categories != nil {
		pb.Categories = p.Categories
	}
	if p.ReadAt != nil {
		pb.ReadAt = timestamppb.New(*p.ReadAt)
	}
	if p.EnrichedAt != nil {
		pb.EnrichedAt = timestamppb.New(*p.EnrichedAt)
	}
	if p.EnrichError != nil {
		pb.EnrichError = p.EnrichError
	}
	if p.EmbedError != nil {
		pb.EmbedError = p.EmbedError
	}
	return pb
}

func buildBibtex(p *model.Paper) string {
	var sb strings.Builder

	entryType := "misc"
	if p.IsPeerReviewed {
		if p.Venue != nil && isJournal(*p.Venue) {
			entryType = "article"
		} else {
			entryType = "inproceedings"
		}
	} else if p.ArxivID != nil {
		entryType = "misc"
	}

	key := bibKey(p)

	sb.WriteString("@" + entryType + "{" + key + ",\n")
	sb.WriteString("  title     = {" + escapeBib(p.Title) + "},\n")
	if p.Authors != nil {
		authors := strings.ReplaceAll(*p.Authors, ", ", " and ")
		sb.WriteString("  author    = {" + escapeBib(authors) + "},\n")
	}
	if p.PublishedDate != nil {
		sb.WriteString(fmt.Sprintf("  year      = {%d},\n", p.PublishedDate.Year()))
	}
	if p.Venue != nil {
		if entryType == "article" {
			sb.WriteString("  journal   = {" + escapeBib(*p.Venue) + "},\n")
		} else if entryType == "inproceedings" {
			sb.WriteString("  booktitle = {" + escapeBib(*p.Venue) + "},\n")
		}
	}
	if p.DOI != nil {
		sb.WriteString("  doi       = {" + *p.DOI + "},\n")
	}
	if p.URL != nil {
		sb.WriteString("  url       = {" + *p.URL + "},\n")
	}
	if p.ArxivID != nil {
		sb.WriteString("  note      = {arXiv:" + *p.ArxivID + "},\n")
	}
	sb.WriteString("}")
	return sb.String()
}

func bibKey(p *model.Paper) string {
	year := ""
	if p.PublishedDate != nil {
		year = fmt.Sprintf("%d", p.PublishedDate.Year())
	}
	author := "unknown"
	if p.Authors != nil {
		parts := strings.Fields(*p.Authors)
		if len(parts) > 0 {
			author = strings.ToLower(strings.Trim(parts[len(parts)-1], ","))
		}
	}
	words := strings.Fields(p.Title)
	titlePart := ""
	for i, w := range words {
		if i >= 3 {
			break
		}
		titlePart += strings.Title(strings.ToLower(strings.Trim(w, ".,;:!?")))
	}
	key := author + year + titlePart
	out := make([]rune, 0, len(key))
	for _, ch := range key {
		if (ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') || (ch >= '0' && ch <= '9') {
			out = append(out, ch)
		}
	}
	return string(out)
}

func isJournal(venue string) bool {
	journalKeywords := []string{
		"journal", "review", "transactions", "lett", "communication",
		"nature", "science", "proceedings",
	}
	lower := strings.ToLower(venue)
	for _, kw := range journalKeywords {
		if strings.Contains(lower, kw) {
			return true
		}
	}
	return false
}

func escapeBib(s string) string {
	return strings.ReplaceAll(s, "}", "\\}")
}

func strVal(s *string) string {
	if s == nil {
		return ""
	}
	return *s
}

func venueTierLabel(tier float64) pcv1.VenueTierLabel {
	switch {
	case tier >= 0.85:
		return pcv1.VenueTierLabel_VENUE_TIER_LABEL_TIER_1
	case tier >= 0.55:
		return pcv1.VenueTierLabel_VENUE_TIER_LABEL_TIER_2
	case tier >= 0.25:
		return pcv1.VenueTierLabel_VENUE_TIER_LABEL_WORKSHOP
	default:
		return pcv1.VenueTierLabel_VENUE_TIER_LABEL_PREPRINT
	}
}

func errOrNotFound(err error, id string) error {
	if err != nil {
		return err
	}
	return fmt.Errorf("paper %q not found", id)
}
