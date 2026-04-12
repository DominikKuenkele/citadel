package queries

import (
	"context"

	"github.com/dominikkuenkele/citadel/backend/internal/features/settings"
)

// ListSettingsQuery fetches all settings.
type ListSettingsQuery struct {
	Repository settings.QueryRepository
}

// Execute fetches all settings.
func (q *ListSettingsQuery) Execute(ctx context.Context) (map[string]interface{}, error) {
	raw, err := q.Repository.ListSettings(ctx)
	if err != nil {
		return nil, err
	}
	out := make(map[string]interface{}, len(raw))
	for k := range raw {
		out[k] = raw[k]
	}
	return out, nil
}

// GetSettingQuery fetches a single setting.
type GetSettingQuery struct {
	Key        string
	Repository settings.QueryRepository
}

// SettingRow is one setting value + metadata.
type SettingRow struct {
	Key       string
	Value     interface{}
	UpdatedAt interface{}
}

// Execute fetches the setting.
func (q *GetSettingQuery) Execute(ctx context.Context) (*SettingRow, error) {
	raw, updatedAt, err := q.Repository.GetSettingRow(ctx, q.Key)
	if err != nil {
		return nil, err
	}
	if raw == nil {
		return nil, nil
	}
	return &SettingRow{
		Key:       q.Key,
		Value:     raw,
		UpdatedAt: updatedAt,
	}, nil
}
