package queries

import (
	"context"

	"github.com/dominikkuenkele/citadel/backend/internal/features/papers"
	"github.com/dominikkuenkele/citadel/backend/internal/model"
)

// ListNotDoneQuery fetches papers that are not fully enriched.
type ListNotDoneQuery struct {
	Page          int
	PageSize      int
	IncludeHidden bool
	Store         papers.QueryStore
}

// ListNotDoneResult is a paginated not-done listing.
type ListNotDoneResult struct {
	Total    int
	Page     int
	PageSize int
	Papers   []*model.Paper
}

// Execute returns papers with pipeline state != enriched.
func (q *ListNotDoneQuery) Execute(ctx context.Context) (ListNotDoneResult, error) {
	if q.Page < 1 {
		q.Page = 1
	}
	if q.PageSize < 1 || q.PageSize > 500 {
		q.PageSize = 100
	}

	items, total, err := q.Store.ListNotDonePapers(ctx, q.Page, q.PageSize, q.IncludeHidden)
	if err != nil {
		return ListNotDoneResult{}, err
	}

	return ListNotDoneResult{
		Total:    total,
		Page:     q.Page,
		PageSize: q.PageSize,
		Papers:   items,
	}, nil
}
