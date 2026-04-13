package papers

import (
	"context"
	"time"

	"github.com/dominikkuenkele/citadel/backend/internal/model"
)

type RankedListParams struct {
	Q                string
	QueryEmbedding   []float32
	Page             int
	PageSize         int
	PeerReviewedOnly bool
	IncludeHidden    bool
	StarredOnly      bool
	MinScore         float64
	Weights          model.Weights
	// Sorting: "relevancy" (default) | "published_date" | "citations" | "author_reputation"
	SortBy  string
	SortDir string // "desc" (default) | "asc"
	// Filters
	DateFrom *time.Time
	DateTo   *time.Time
	Venues   []string
	Authors  []string
}

type RankedPaper struct {
	Paper     *model.Paper
	Total     float64
	Recency   float64
	Velocity  float64
	TotalRows int
}

type TextEmbedder interface {
	EmbedTexts(ctx context.Context, texts []string) ([][]byte, error)
}

// QueryStore is the repository boundary for paper read operations.
type QueryStore interface {
	ListPapersRanked(ctx context.Context, params RankedListParams) ([]RankedPaper, error)
	GetPaper(ctx context.Context, id string) (*model.Paper, error)
	GetSimilarPapers(ctx context.Context, paperID string, n int) ([]*model.Paper, error)
	ListBookmarkedPapers(ctx context.Context) ([]*model.Paper, error)
	ListNotDonePapers(ctx context.Context, page, pageSize int, includeHidden bool) ([]*model.Paper, int, error)
	SearchVenues(ctx context.Context, q string, limit int) ([]string, error)
}

// CommandStore is the repository boundary for paper write operations.
type CommandStore interface {
	ToggleBookmark(ctx context.Context, id string) (*model.Paper, error)
	ToggleStar(ctx context.Context, id string) (*model.Paper, error)
	ToggleHide(ctx context.Context, id string) (*model.Paper, error)
	MarkRead(ctx context.Context, id string) (*model.Paper, error)
}

// SettingsReader loads ranking config.
type SettingsReader interface {
	GetSettingWeightsMap(ctx context.Context) map[string]float64
	GetClusters(ctx context.Context) ([]model.Cluster, error)
}
