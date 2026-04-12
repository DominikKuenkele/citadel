package db

import (
	"context"
	"fmt"
	"time"

	"github.com/lib/pq"
)

// GetCachedAuthors looks up stored h-index values.
// Returns the fresh cached entries and the IDs that must be fetched remotely.
func (s *Store) GetCachedAuthors(ctx context.Context, ids []string, cutoff time.Time) (cached map[string]int, missing []string, err error) {
	cached = map[string]int{}
	if len(ids) == 0 {
		return cached, nil, nil
	}
	rows, qErr := s.db.QueryContext(ctx,
		`SELECT s2_author_id, hindex, fetched_at FROM authors WHERE s2_author_id = ANY($1)`,
		pq.Array(ids))
	if qErr != nil {
		// Treat DB errors as "all missing" so the caller can still fetch remotely.
		return cached, append(missing, ids...), nil
	}
	defer rows.Close()

	type entry struct {
		h  int
		ft *time.Time
	}
	found := map[string]entry{}
	for rows.Next() {
		var id string
		var h int
		var ft *time.Time
		if rows.Scan(&id, &h, &ft) == nil {
			found[id] = entry{h, ft}
		}
	}

	for _, aid := range ids {
		if e, ok := found[aid]; ok && e.ft != nil && e.ft.After(cutoff) {
			cached[aid] = e.h
		} else {
			missing = append(missing, aid)
		}
	}
	return cached, missing, nil
}

// UpsertAuthors stores fresh h-index values into the authors cache table.
func (s *Store) UpsertAuthors(ctx context.Context, indexes map[string]int, now time.Time) error {
	for id, h := range indexes {
		_, err := s.db.ExecContext(ctx, `
			INSERT INTO authors (s2_author_id, hindex, fetched_at)
			VALUES ($1, $2, $3)
			ON CONFLICT (s2_author_id) DO UPDATE
				SET hindex = EXCLUDED.hindex, fetched_at = EXCLUDED.fetched_at`,
			id, h, now)
		if err != nil {
			return fmt.Errorf("upsertAuthors %q: %w", id, err)
		}
	}
	return nil
}
