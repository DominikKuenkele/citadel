package settings

import (
	"context"
	"encoding/json"
	"time"

	"github.com/dominikkuenkele/citadel/backend/internal/infrastructure/db"
	"github.com/dominikkuenkele/citadel/backend/internal/model"
)

// QueryRepository reads settings and statistics.
type QueryRepository interface {
	GetPaperCounts(ctx context.Context) (db.PaperCounts, error)
	GetPipelineStateCounts(ctx context.Context) (map[string]int, error)
	GetSettingInt(ctx context.Context, key string, def int) int
	GetSettingStringSlice(ctx context.Context, key string, def []string) []string
	GetSettingFloat32Map(ctx context.Context, key string, def map[string]float32) map[string]float32
	GetSettingWeightsMap(ctx context.Context) map[string]float64
	ListSettings(ctx context.Context) (map[string]json.RawMessage, error)
	GetSettingRow(ctx context.Context, key string) (json.RawMessage, *time.Time, error)
	ListACLCollectionState(ctx context.Context) ([]db.ACLCollectionState, error)
	GetACLSourceRevision(ctx context.Context) (string, error)
	GetClusters(ctx context.Context) ([]model.Cluster, error)
}

// CommandRepository writes settings.
type CommandRepository interface {
	SetSetting(ctx context.Context, key string, value interface{}) error
	InvalidateSettingsCache()
	ReloadACLCollection(ctx context.Context, collectionID string) error
	CreateOrUpdateCluster(ctx context.Context, cluster model.Cluster) error
	DeleteCluster(ctx context.Context, id string) error
}

// ScoreTrigger triggers score recalculation.
type ScoreTrigger interface {
	TriggerScores()
}

// CrawlScheduler triggers crawl pipelines.
type CrawlScheduler interface {
	RunNow(ctx context.Context) bool
	RunArxivBackfillNow(ctx context.Context) bool
	RunACLBackfillNow(ctx context.Context) bool
	IsRunning() bool
}
