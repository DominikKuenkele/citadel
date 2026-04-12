package commands

import (
	"context"

	"github.com/dominikkuenkele/citadel/backend/internal/features/papers"
	"github.com/dominikkuenkele/citadel/backend/internal/model"
)

// ToggleBookmarkCommand toggles the bookmark flag on a paper.
type ToggleBookmarkCommand struct {
	PaperID string
	Store   papers.CommandStore
}

// Execute toggles the bookmark.
func (c *ToggleBookmarkCommand) Execute(ctx context.Context) (*model.Paper, error) {
	return c.Store.ToggleBookmark(ctx, c.PaperID)
}

// ToggleStarCommand toggles the star flag on a paper.
type ToggleStarCommand struct {
	PaperID string
	Store   papers.CommandStore
}

// Execute toggles the star.
func (c *ToggleStarCommand) Execute(ctx context.Context) (*model.Paper, error) {
	return c.Store.ToggleStar(ctx, c.PaperID)
}

// ToggleHideCommand toggles the hide flag on a paper.
type ToggleHideCommand struct {
	PaperID string
	Store   papers.CommandStore
}

// Execute toggles the hide flag.
func (c *ToggleHideCommand) Execute(ctx context.Context) (*model.Paper, error) {
	return c.Store.ToggleHide(ctx, c.PaperID)
}

// MarkReadCommand toggles the read state on a paper.
type MarkReadCommand struct {
	PaperID string
	Store   papers.CommandStore
}

// Execute toggles the read state.
func (c *MarkReadCommand) Execute(ctx context.Context) (*model.Paper, error) {
	return c.Store.MarkRead(ctx, c.PaperID)
}
