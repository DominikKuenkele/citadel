package pipeline

import (
	"context"

	"github.com/dominikkuenkele/citadel/backend/internal/model"
)

// SettingsReader is the subset of settings operations needed by the pipeline.
type SettingsReader interface {
	GetSetting(ctx context.Context, key string, def any) any
	GetSettingInt(ctx context.Context, key string, def int) int
	GetSettingBool(ctx context.Context, key string, def bool) bool
	GetSettingStringSlice(ctx context.Context, key string, def []string) []string
	GetSettingFloat32Map(ctx context.Context, key string, def map[string]float32) map[string]float32
	GetSettingWeightsMap(ctx context.Context) map[string]float64
}

// Config is the typed pipeline runtime configuration loaded from settings.
type Config struct {
	ArxivCategories    []string
	ACLVenueScores     map[string]float32
	VenueScores        map[string]float32
	Tier1Keywords      []string
	Tier2Keywords      []string
	Weights            model.Weights
	PipelineChunkSize  int
	CrawlIntervalSec   int
	EnrichIntervalSec  int
	EmbedIntervalSec   int
	AuthorRefreshDays  int
	CitationRefreshNew int
	CitationRefreshMid int
	CitationRefreshOld int
	EmbedBatchSize     int
	EnrichBatchSize    int
	EnrichRetryFailed  bool
	EnrichRetryBatch   int
	EnrichMaxRetries   int
	EnrichRetryAfterH  int
	EnrichCooldownSec  int
	RefreshBatchSize   int
}

// LoadConfig reads and normalizes pipeline settings.
func LoadConfig(ctx context.Context, settings SettingsReader) *Config {
	cfg := &Config{
		ArxivCategories:    settings.GetSettingStringSlice(ctx, "arxiv_categories", []string{"cs.CL", "cs.AI", "cs.LG"}),
		ACLVenueScores:     settings.GetSettingFloat32Map(ctx, "acl_venue_scores", nil),
		VenueScores:        settings.GetSettingFloat32Map(ctx, "venue_scores", nil),
		Tier1Keywords:      settings.GetSettingStringSlice(ctx, "venue_tier1_keywords", nil),
		Tier2Keywords:      settings.GetSettingStringSlice(ctx, "venue_tier2_keywords", nil),
		PipelineChunkSize:  settings.GetSettingInt(ctx, "pipeline_chunk_size", 1000),
		CrawlIntervalSec:   settings.GetSettingInt(ctx, "crawl_interval_seconds", 60),
		EnrichIntervalSec:  settings.GetSettingInt(ctx, "enrich_interval_seconds", 30),
		EmbedIntervalSec:   settings.GetSettingInt(ctx, "embed_interval_seconds", 30),
		AuthorRefreshDays:  settings.GetSettingInt(ctx, "author_refresh_days", 30),
		CitationRefreshNew: settings.GetSettingInt(ctx, "citation_refresh_days_new", 7),
		CitationRefreshMid: settings.GetSettingInt(ctx, "citation_refresh_days_mid", 30),
		CitationRefreshOld: settings.GetSettingInt(ctx, "citation_refresh_days_old", 90),
		EmbedBatchSize:     settings.GetSettingInt(ctx, "embed_batch_size", 200),
		EnrichBatchSize:    settings.GetSettingInt(ctx, "enrich_batch_size", 1000),
		EnrichRetryFailed:  settings.GetSettingBool(ctx, "enrich_retry_failed_enabled", true),
		EnrichRetryBatch:   settings.GetSettingInt(ctx, "enrich_retry_failed_batch_size", 250),
		EnrichMaxRetries:   settings.GetSettingInt(ctx, "enrich_max_retries", 7),
		EnrichRetryAfterH:  settings.GetSettingInt(ctx, "enrich_retry_after_hours", 24),
		EnrichCooldownSec:  settings.GetSettingInt(ctx, "enrich_error_cooldown_seconds", 10),
		RefreshBatchSize:   settings.GetSettingInt(ctx, "refresh_batch_size", 200),
	}

	wm := settings.GetSettingWeightsMap(ctx)
	if wm != nil {
		cfg.Weights = model.Weights{
			Recency:   orDefault(wm["recency"], 0.15),
			Citations: orDefault(wm["citations"], 0.10),
			Keyword:   orDefault(wm["keyword"], 0.25),
			Venue:     orDefault(wm["venue"], 0.25),
			Velocity:  orDefault(wm["velocity"], 0.15),
			Author:    orDefault(wm["author"], 0.10),
		}
	} else {
		cfg.Weights = model.DefaultWeights()
	}

	return cfg
}
func orDefault(v, def float64) float64 {
	if v == 0 {
		return def
	}
	return v
}
