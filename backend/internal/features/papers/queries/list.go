package queries

import (
	"context"
	"strings"
	"time"

	"github.com/dominikkuenkele/citadel/backend/internal/application"
	"github.com/dominikkuenkele/citadel/backend/internal/features/papers"
	featurespapers "github.com/dominikkuenkele/citadel/backend/internal/features/papers"
	"github.com/dominikkuenkele/citadel/backend/internal/model"
)

// ListQuery fetches and scores papers according to query parameters.
type ListQuery struct {
	Q                string
	ClusterID        string
	Page             int
	PageSize         int
	PeerReviewedOnly bool
	IncludeHidden    bool
	StarredOnly      bool
	MinScore         float64
	SortBy           string
	SortDir          string
	DateFrom         *time.Time
	DateTo           *time.Time
	Venues           []string
	Authors          []string
	Store            papers.QueryStore
	SettingsReader   papers.SettingsReader
	Embedder         featurespapers.TextEmbedder
}

// ListResult is the output of a list query.
type ListResult struct {
	Total    int
	Page     int
	PageSize int
	Papers   []*PaperView
}

// PaperView is the query result item: model + computed scores.
type PaperView struct {
	Paper    *model.Paper
	Total    float64
	Recency  float64
	Velocity float64
}

// Execute runs the list query.
func (q *ListQuery) Execute(ctx context.Context) (ListResult, error) {
	if q.Page < 1 {
		q.Page = 1
	}
	if q.PageSize < 1 || q.PageSize > 200 {
		q.PageSize = 20
	}

	wm := q.SettingsReader.GetSettingWeightsMap(ctx)
	w := application.WeightsFromMap(wm)

	var queryEmbedding []float32
	// Semantic ranking is only active when a cluster is selected.
	if q.ClusterID != "" && q.Embedder != nil {
		clusters, err := q.SettingsReader.GetClusters(ctx)
		if err == nil {
			for _, c := range clusters {
				if c.ID == q.ClusterID {
					embedTarget := strings.Join(c.Keywords, " ")
					embeddings, err := q.Embedder.EmbedTexts(ctx, []string{embedTarget})
					if err == nil && len(embeddings) > 0 {
						queryEmbedding = application.Float32sFromBytes(embeddings[0])
					}
					break
				}
			}
		}
	}

	ranked, err := q.Store.ListPapersRanked(ctx, featurespapers.RankedListParams{
		Q:                q.Q,
		QueryEmbedding:   queryEmbedding,
		Page:             q.Page,
		PageSize:         q.PageSize,
		PeerReviewedOnly: q.PeerReviewedOnly,
		IncludeHidden:    q.IncludeHidden,
		StarredOnly:      q.StarredOnly,
		MinScore:         q.MinScore,
		Weights:          w,
		SortBy:           q.SortBy,
		SortDir:          q.SortDir,
		DateFrom:         q.DateFrom,
		DateTo:           q.DateTo,
		Venues:           q.Venues,
		Authors:          q.Authors,
	})
	if err != nil {
		return ListResult{}, err
	}

	paginated := make([]*PaperView, len(ranked))
	total := 0
	for i, row := range ranked {
		paginated[i] = &PaperView{
			Paper:    row.Paper,
			Total:    row.Total,
			Recency:  row.Recency,
			Velocity: row.Velocity,
		}
		if row.TotalRows > total {
			total = row.TotalRows
		}
	}

	return ListResult{
		Total:    total,
		Page:     q.Page,
		PageSize: q.PageSize,
		Papers:   paginated,
	}, nil
}
