package db

import (
	"context"
	"fmt"

	"github.com/dominikkuenkele/citadel/backend/internal/application/userctx"
	"github.com/dominikkuenkele/citadel/backend/internal/model"
	"github.com/lib/pq"
)

func (s *Store) GetClusters(ctx context.Context) ([]model.Cluster, error) {
	userID := userctx.UserIDFromContext(ctx)
	rows, err := s.db.QueryContext(ctx, `
		SELECT id, name, keywords
		FROM user_clusters
		WHERE user_id = $1
		ORDER BY created_at DESC
	`, userID)
	if err != nil {
		return nil, fmt.Errorf("query clusters: %w", err)
	}
	defer rows.Close()

	var clusters []model.Cluster
	for rows.Next() {
		var c model.Cluster
		var keywords pq.StringArray
		if err := rows.Scan(&c.ID, &c.Name, &keywords); err != nil {
			return nil, fmt.Errorf("scan cluster: %w", err)
		}
		c.Keywords = []string(keywords)
		clusters = append(clusters, c)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("rows error: %w", err)
	}
	return clusters, nil
}

func (s *Store) CreateOrUpdateCluster(ctx context.Context, cluster model.Cluster) error {
	userID := userctx.UserIDFromContext(ctx)

	// Ensure keywords is never nil (convert to empty slice)
	keywords := cluster.Keywords
	if keywords == nil {
		keywords = []string{}
	}

	_, err := s.db.ExecContext(ctx, `
		INSERT INTO user_clusters (user_id, id, name, keywords, created_at, updated_at)
		VALUES ($1, $2, $3, $4, now(), now())
		ON CONFLICT (user_id, id) DO UPDATE SET
			name = EXCLUDED.name,
			keywords = EXCLUDED.keywords,
			updated_at = now()
	`, userID, cluster.ID, cluster.Name, pq.Array(keywords))
	if err != nil {
		return fmt.Errorf("create or update cluster: %w", err)
	}
	return nil
}

func (s *Store) DeleteCluster(ctx context.Context, id string) error {
	userID := userctx.UserIDFromContext(ctx)
	result, err := s.db.ExecContext(ctx, `DELETE FROM user_clusters WHERE user_id = $1 AND id = $2`, userID, id)
	if err != nil {
		return fmt.Errorf("delete cluster: %w", err)
	}
	rows, err := result.RowsAffected()
	if err != nil {
		return fmt.Errorf("rows affected: %w", err)
	}
	if rows == 0 {
		return fmt.Errorf("cluster not found")
	}
	return nil
}
