package queries

import (
	"context"

	"github.com/dominikkuenkele/citadel/backend/internal/features/papers"
	"github.com/dominikkuenkele/citadel/backend/internal/model"
)

// GetPaperQuery fetches a single paper by ID.
type GetPaperQuery struct {
	PaperID string
	Store   papers.QueryStore
}

// Execute fetches the paper.
func (q *GetPaperQuery) Execute(ctx context.Context) (*model.Paper, error) {
	return q.Store.GetPaper(ctx, q.PaperID)
}
