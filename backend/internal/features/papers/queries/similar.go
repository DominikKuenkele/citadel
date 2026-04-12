package queries

import (
	"context"

	"github.com/dominikkuenkele/citadel/backend/internal/features/papers"
	"github.com/dominikkuenkele/citadel/backend/internal/model"
)

// GetSimilarQuery fetches papers similar to a given paper.
type GetSimilarQuery struct {
	PaperID string
	N       int
	Store   papers.QueryStore
}

// Execute fetches similar papers.
func (q *GetSimilarQuery) Execute(ctx context.Context) ([]*model.Paper, error) {
	if q.N <= 0 {
		q.N = 5
	}
	if q.N > 100 {
		q.N = 100
	}
	return q.Store.GetSimilarPapers(ctx, q.PaperID, q.N)
}
