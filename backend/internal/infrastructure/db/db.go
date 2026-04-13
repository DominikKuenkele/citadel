// Package db provides the PostgreSQL-backed Store and repository interfaces.
//
// Usage: call Open to get a *Store; pass the interfaces (PaperStore,
// SettingsStore, AuthorCacher) to consumers rather than the concrete *Store type.
package db

import (
	"context"
	"database/sql"
	"encoding/json"
	"fmt"
	"sync"
	"time"

	_ "github.com/lib/pq"

	"github.com/dominikkuenkele/citadel/backend/internal/model"
)

// Store is the concrete implementation backed by a *sql.DB connection pool.
// It satisfies PaperStore, SettingsStore and AuthorCacher.
type Store struct {
	db              *sql.DB
	settingsCache   map[string]any
	settingsCacheMu sync.RWMutex
}

// ACLCollectionState stores persisted ACL collection sync state.
type ACLCollectionState struct {
	CollectionID  string
	Loaded        bool
	ReloadPending bool
}

// Open creates a new Store connected to the given PostgreSQL URL.
func Open(ctx context.Context, url string) (*Store, error) {
	sqlDB, err := sql.Open("postgres", url)
	if err != nil {
		return nil, fmt.Errorf("sql.Open: %w", err)
	}
	if err := sqlDB.PingContext(ctx); err != nil {
		return nil, fmt.Errorf("db ping: %w", err)
	}
	return &Store{db: sqlDB, settingsCache: map[string]any{}}, nil
}

// Close releases the underlying connection pool.
func (s *Store) Close() {
	s.db.Close()
}

// rowScanner is satisfied by both *sql.Row and *sql.Rows.
type rowScanner interface {
	Scan(dest ...any) error
}

// PaperCounts holds aggregate counts across all papers.
type PaperCounts struct {
	Total        int
	PeerReviewed int
	Bookmarked   int
	Starred      int
	Hidden       int
	Enriched     int
	Embedded     int
}

// PendingEnrichPaper is a source-agnostic paper reference for enrichment.
// LookupID format: "ARXIV:<id>" | "DOI:<doi>" | "ACL:<id>".
type PendingEnrichPaper struct {
	ID       string
	LookupID string
}

// EnrichmentUpdate bundles one paper ID with its enrichment payload.
type EnrichmentUpdate struct {
	PaperID string
	Result  *model.EnrichmentResult
}

// ── Repository interfaces ─────────────────────────────────────────────────────

// PaperStore covers all paper read/write and pipeline-state operations.
type PaperStore interface {
	GetPaper(ctx context.Context, id string) (*model.Paper, error)
	GetPaperByArxivID(ctx context.Context, baseID string) (*model.Paper, error)
	ListPapersForScoring(ctx context.Context) ([]*model.Paper, error)
	ListBookmarkedPapers(ctx context.Context) ([]*model.Paper, error)
	ListUnenrichedPapers(ctx context.Context, limit int) ([]*model.Paper, error)
	ListUnembeddedPapers(ctx context.Context, limit int) ([]*model.Paper, error)
	GetSimilarPapers(ctx context.Context, paperID string, n int) ([]*model.Paper, error)
	GetPaperCounts(ctx context.Context) (PaperCounts, error)
	GetPipelineStateCounts(ctx context.Context) (map[string]int, error)
	GetLastEnrichAt(ctx context.Context) (*time.Time, error)
	QueryPendingEnrich(ctx context.Context, limit int) ([]PendingEnrichPaper, error)
	QueryFailedEnrichByPolicy(ctx context.Context, limit, maxRetries, retryAfterHours int) ([]PendingEnrichPaper, error)
	QueryPendingEmbed(ctx context.Context, limit int, exclude []string) ([]*model.Paper, error)
	QueryStaleArxiv(ctx context.Context, now time.Time, refreshNew, refreshMid, refreshOld, limit int) ([]string, error)
	InsertPapers(ctx context.Context, papers []*model.PaperData) (int, error)
	InsertPaper(ctx context.Context, p *model.PaperData) error
	GetExistingIDs(ctx context.Context, ids []string) (map[string]bool, error)
	ApplyEnrichments(ctx context.Context, updates []EnrichmentUpdate, now time.Time) error
	MarkEnrichFailed(ctx context.Context, paperID, reason string, now time.Time) error
	MarkEnrichNoRetry(ctx context.Context, paperID, reason string, now time.Time) error
	ApplyEmbedding(ctx context.Context, paperID string, blob []byte, now time.Time) error
	MarkEmbedFailed(ctx context.Context, paperID, reason string, now time.Time) error
	UpdateStableScoresBatch(ctx context.Context, updates []model.StableScoreUpdate) error
	ApplyEnrichmentForStale(ctx context.Context, paperID string, r *model.EnrichmentResult, now time.Time) error
	ToggleBookmark(ctx context.Context, id string) (*model.Paper, error)
	ToggleStar(ctx context.Context, id string) (*model.Paper, error)
	ToggleHide(ctx context.Context, id string) (*model.Paper, error)
	MarkRead(ctx context.Context, id string) (*model.Paper, error)
}

// SettingsStore covers key-value settings persistence.
type SettingsStore interface {
	GetSetting(ctx context.Context, key string, def any) any
	GetSettingFloat(ctx context.Context, key string, def float64) float64
	GetSettingInt(ctx context.Context, key string, def int) int
	GetSettingBool(ctx context.Context, key string, def bool) bool
	GetSettingStringSlice(ctx context.Context, key string, def []string) []string
	GetSettingFloat32Map(ctx context.Context, key string, def map[string]float32) map[string]float32
	GetSettingWeightsMap(ctx context.Context) map[string]float64
	SetSetting(ctx context.Context, key string, value any) error
	ListSettings(ctx context.Context) (map[string]json.RawMessage, error)
	GetSettingRow(ctx context.Context, key string) (json.RawMessage, *time.Time, error)
	SeedDefaults(ctx context.Context, defaults map[string]any) error
	InvalidateSettingsCache()
}

// ACLStateStore covers ACL collection/revision state persistence.
type ACLStateStore interface {
	ListACLCollectionState(ctx context.Context) ([]ACLCollectionState, error)
	ReplaceACLCollectionState(ctx context.Context, loadedIDs []string, reloadIDs []string) error
	ReloadACLCollection(ctx context.Context, collectionID string) error
	GetACLSourceRevision(ctx context.Context) (string, error)
	SetACLSourceRevision(ctx context.Context, revision string) error
}

// AuthorCacher covers the author h-index cache table.
type AuthorCacher interface {
	GetCachedAuthors(ctx context.Context, ids []string, cutoff time.Time) (cached map[string]int, missing []string, err error)
	UpsertAuthors(ctx context.Context, indexes map[string]int, now time.Time) error
}
