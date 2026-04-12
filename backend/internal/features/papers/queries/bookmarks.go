package queries

import (
	"context"

	"github.com/dominikkuenkele/citadel/backend/internal/features/papers"
	"github.com/dominikkuenkele/citadel/backend/internal/model"
)

// ListBookmarksQuery fetches all bookmarked papers.
type ListBookmarksQuery struct {
	Store papers.QueryStore
}

// Execute fetches bookmarked papers.
func (q *ListBookmarksQuery) Execute(ctx context.Context) ([]*model.Paper, error) {
	return q.Store.ListBookmarkedPapers(ctx)
}
