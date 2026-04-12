package db

import (
	"context"
	"database/sql"
	"encoding/json"
	"fmt"
	"time"
)

func (s *Store) InvalidateSettingsCache() {
	s.settingsCacheMu.Lock()
	s.settingsCache = map[string]any{}
	s.settingsCacheMu.Unlock()
}

func (s *Store) GetSetting(ctx context.Context, key string, def any) any {
	s.settingsCacheMu.RLock()
	if v, ok := s.settingsCache[key]; ok {
		s.settingsCacheMu.RUnlock()
		return v
	}
	s.settingsCacheMu.RUnlock()

	var raw []byte
	err := s.db.QueryRowContext(ctx,
		`SELECT value FROM settings WHERE key = $1`, key,
	).Scan(&raw)
	if err != nil {
		return def
	}
	var v any
	if err := json.Unmarshal(raw, &v); err != nil {
		return def
	}
	s.settingsCacheMu.Lock()
	s.settingsCache[key] = v
	s.settingsCacheMu.Unlock()
	return v
}

func (s *Store) GetSettingFloat(ctx context.Context, key string, def float64) float64 {
	v := s.GetSetting(ctx, key, def)
	switch t := v.(type) {
	case float64:
		return t
	case json.Number:
		f, _ := t.Float64()
		return f
	}
	return def
}

func (s *Store) GetSettingInt(ctx context.Context, key string, def int) int {
	v := s.GetSetting(ctx, key, def)
	switch t := v.(type) {
	case float64:
		return int(t)
	case int:
		return t
	}
	return def
}

func (s *Store) GetSettingBool(ctx context.Context, key string, def bool) bool {
	v := s.GetSetting(ctx, key, def)
	if b, ok := v.(bool); ok {
		return b
	}
	return def
}

func (s *Store) GetSettingStringSlice(ctx context.Context, key string, def []string) []string {
	v := s.GetSetting(ctx, key, nil)
	if v == nil {
		return def
	}
	switch t := v.(type) {
	case []any:
		out := make([]string, 0, len(t))
		for _, item := range t {
			if str, ok := item.(string); ok {
				out = append(out, str)
			}
		}
		return out
	case []string:
		return t
	}
	return def
}

func (s *Store) GetSettingFloat32Map(ctx context.Context, key string, def map[string]float32) map[string]float32 {
	v := s.GetSetting(ctx, key, nil)
	if v == nil {
		return def
	}
	if m, ok := v.(map[string]any); ok {
		out := make(map[string]float32, len(m))
		for k, val := range m {
			if f, ok := val.(float64); ok {
				out[k] = float32(f)
			}
		}
		return out
	}
	return def
}

func (s *Store) GetSettingWeightsMap(ctx context.Context) map[string]float64 {
	v := s.GetSetting(ctx, "ranking_weights", nil)
	if v == nil {
		return nil
	}
	if m, ok := v.(map[string]any); ok {
		out := make(map[string]float64, len(m))
		for k, val := range m {
			if f, ok := val.(float64); ok {
				out[k] = f
			}
		}
		return out
	}
	return nil
}

func (s *Store) SetSetting(ctx context.Context, key string, value any) error {
	raw, err := json.Marshal(value)
	if err != nil {
		return fmt.Errorf("marshal setting: %w", err)
	}
	_, err = s.db.ExecContext(ctx, `
		INSERT INTO settings (key, value, updated_at)
		VALUES ($1, $2, now())
		ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_at = now()
	`, key, raw)
	if err != nil {
		return fmt.Errorf("upsert setting: %w", err)
	}
	s.settingsCacheMu.Lock()
	delete(s.settingsCache, key)
	s.settingsCacheMu.Unlock()
	return nil
}

func (s *Store) ListSettings(ctx context.Context) (map[string]json.RawMessage, error) {
	rows, err := s.db.QueryContext(ctx, `SELECT key, value FROM settings ORDER BY key`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := map[string]json.RawMessage{}
	for rows.Next() {
		var key string
		var raw []byte
		if err := rows.Scan(&key, &raw); err != nil {
			return nil, err
		}
		out[key] = raw
	}
	return out, rows.Err()
}

func (s *Store) GetSettingRow(ctx context.Context, key string) (json.RawMessage, *time.Time, error) {
	var raw []byte
	var updatedAt *time.Time
	err := s.db.QueryRowContext(ctx,
		`SELECT value, updated_at FROM settings WHERE key = $1`, key,
	).Scan(&raw, &updatedAt)
	if err == sql.ErrNoRows {
		return nil, nil, nil
	}
	return raw, updatedAt, err
}

func (s *Store) SeedDefaults(ctx context.Context, defaults map[string]any) error {
	for key, val := range defaults {
		raw, err := json.Marshal(val)
		if err != nil {
			continue
		}
		_, err = s.db.ExecContext(ctx, `
			INSERT INTO settings (key, value, updated_at)
			VALUES ($1, $2, now())
			ON CONFLICT (key) DO NOTHING
		`, key, raw)
		if err != nil {
			return fmt.Errorf("seed setting %q: %w", key, err)
		}
	}
	return nil
}
