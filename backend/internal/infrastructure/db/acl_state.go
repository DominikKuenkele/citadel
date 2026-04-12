package db

import (
	"context"
	"database/sql"
	"fmt"
)

func (s *Store) ListACLCollectionState(ctx context.Context) ([]ACLCollectionState, error) {
	rows, err := s.db.QueryContext(ctx, `
SELECT collection_id, loaded, reload_pending
FROM acl_collection_state
ORDER BY collection_id`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	out := make([]ACLCollectionState, 0)
	for rows.Next() {
		var state ACLCollectionState
		if err := rows.Scan(&state.CollectionID, &state.Loaded, &state.ReloadPending); err != nil {
			return nil, err
		}
		out = append(out, state)
	}
	return out, rows.Err()
}

func (s *Store) ReplaceACLCollectionState(ctx context.Context, loadedIDs []string, reloadIDs []string) error {
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return err
	}
	defer tx.Rollback()

	if _, err := tx.ExecContext(ctx, `TRUNCATE TABLE acl_collection_state`); err != nil {
		return err
	}

	union := make(map[string]ACLCollectionState, len(loadedIDs)+len(reloadIDs))
	for _, id := range loadedIDs {
		if id == "" {
			continue
		}
		union[id] = ACLCollectionState{CollectionID: id, Loaded: true, ReloadPending: false}
	}
	for _, id := range reloadIDs {
		if id == "" {
			continue
		}
		state := union[id]
		state.CollectionID = id
		state.ReloadPending = true
		union[id] = state
	}

	for _, state := range union {
		if _, err := tx.ExecContext(ctx, `
INSERT INTO acl_collection_state (collection_id, loaded, reload_pending, last_synced_at, updated_at)
VALUES ($1, $2, $3, CASE WHEN $2 THEN now() ELSE NULL END, now())`,
			state.CollectionID,
			state.Loaded,
			state.ReloadPending,
		); err != nil {
			return err
		}
	}

	if err := tx.Commit(); err != nil {
		return err
	}
	return nil
}

func (s *Store) ReloadACLCollection(ctx context.Context, collectionID string) error {
	_, err := s.db.ExecContext(ctx, `
INSERT INTO acl_collection_state (collection_id, loaded, reload_pending, updated_at)
VALUES ($1, false, true, now())
ON CONFLICT (collection_id) DO UPDATE SET
	reload_pending = true,
	updated_at = now()`, collectionID)
	return err
}

func (s *Store) GetACLSourceRevision(ctx context.Context) (string, error) {
	var revision sql.NullString
	err := s.db.QueryRowContext(ctx,
		`SELECT source_revision FROM acl_sync_state WHERE id = TRUE`,
	).Scan(&revision)
	if err == sql.ErrNoRows {
		return "", nil
	}
	if err != nil {
		return "", err
	}
	if !revision.Valid {
		return "", nil
	}
	return revision.String, nil
}

func (s *Store) SetACLSourceRevision(ctx context.Context, revision string) error {
	_, err := s.db.ExecContext(ctx, `
INSERT INTO acl_sync_state (id, source_revision, updated_at)
VALUES (TRUE, $1, now())
ON CONFLICT (id) DO UPDATE SET
	source_revision = EXCLUDED.source_revision,
	updated_at = now()`, revision)
	if err != nil {
		return fmt.Errorf("upsert acl source revision: %w", err)
	}
	return nil
}
