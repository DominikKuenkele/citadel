// Package scheduler manages the pipeline worker goroutines and their triggers.
//
// Channel topology:
//
//	crawlTicker + RunNow() ──→ enrichTrigger ──→ embedTrigger
//	(daily)                        │
//	                               └──→ scoresTrigger
//
// Fallback tickers: enrich every 10 min, embed every 2 min, scores every 24 h.
// Pre-signalling enrichTrigger and embedTrigger on Start drains any papers
// stranded by a previous crash.
package scheduler

import (
	"context"
	"log/slog"
	"sync"
	"time"
)

// WorkerService is the scheduler-facing orchestration boundary.
// The concrete implementation lives in the pipeline package.
type WorkerService interface {
	FetchAndInsert(ctx context.Context) (int, error)
	BackfillArxiv(ctx context.Context) (int, error)
	BackfillACL(ctx context.Context) (int, error)
	StageEnrich(ctx context.Context) (count int, hasMore bool, err error)
	StageEmbed(ctx context.Context) (hasMore bool, err error)
	RefreshStale(ctx context.Context)
	UpdateScores(ctx context.Context)
	CrawlInterval(ctx context.Context) time.Duration
	EnrichInterval(ctx context.Context) time.Duration
	EmbedInterval(ctx context.Context) time.Duration
}

// Scheduler manages the five pipeline worker goroutines.
type Scheduler struct {
	workers       WorkerService
	runNowCh      chan struct{}
	backfillNowCh chan struct{}
	aclBackfillCh chan struct{}
	enrichTrigger chan struct{}
	embedTrigger  chan struct{}
	scoresTrigger chan struct{}
	cancel        context.CancelFunc

	crawlMu      sync.Mutex
	crawlRunning bool
}

// New creates a new Scheduler.
func New(workers WorkerService) *Scheduler {
	return &Scheduler{
		workers:       workers,
		runNowCh:      make(chan struct{}, 1),
		backfillNowCh: make(chan struct{}, 1),
		aclBackfillCh: make(chan struct{}, 1),
		enrichTrigger: make(chan struct{}, 1),
		embedTrigger:  make(chan struct{}, 1),
		scoresTrigger: make(chan struct{}, 1),
	}
}

// Start launches all worker goroutines and pre-signals enrich/embed to drain
// any papers stranded by a previous crash.
func (s *Scheduler) Start() {
	ctx, cancel := context.WithCancel(context.Background())
	s.cancel = cancel

	// Pick up stranded papers immediately on restart.
	s.signal(s.enrichTrigger)
	s.signal(s.embedTrigger)

	go s.crawlWorker(ctx)
	// go s.enrichWorker(ctx)
	// go s.embedWorker(ctx)
	go s.refreshWorker(ctx)
	go s.scoresWorker(ctx)

	slog.Info("scheduler: started (5 workers)")
}

// Stop gracefully shuts down all worker goroutines.
func (s *Scheduler) Stop() {
	if s.cancel != nil {
		s.cancel()
	}
}

// RunNow triggers an immediate crawl. Returns false if a crawl is already running.
func (s *Scheduler) RunNow(_ context.Context) bool {
	select {
	case s.runNowCh <- struct{}{}:
		return true
	default:
		return false
	}
}

// RunArxivBackfillNow triggers an immediate full arXiv backfill.
// Returns false if a backfill trigger is already queued.
func (s *Scheduler) RunArxivBackfillNow(_ context.Context) bool {
	select {
	case s.backfillNowCh <- struct{}{}:
		return true
	default:
		return false
	}
}

// RunACLBackfillNow triggers an immediate full ACL backfill.
// Returns false if a backfill trigger is already queued.
func (s *Scheduler) RunACLBackfillNow(_ context.Context) bool {
	select {
	case s.aclBackfillCh <- struct{}{}:
		return true
	default:
		return false
	}
}

// TriggerScores schedules an immediate score recomputation.
func (s *Scheduler) TriggerScores() {
	s.signal(s.scoresTrigger)
}

// IsRunning reports whether a crawl is currently in progress.
func (s *Scheduler) IsRunning() bool {
	s.crawlMu.Lock()
	defer s.crawlMu.Unlock()
	return s.crawlRunning
}

// signal performs a non-blocking send on ch. If ch already has a pending
// signal the new one is dropped — the worker will process it on its next tick.
func (s *Scheduler) signal(ch chan struct{}) {
	select {
	case ch <- struct{}{}:
	default:
	}
}

// ── Workers ───────────────────────────────────────────────────────────────────

func (s *Scheduler) crawlWorker(ctx context.Context) {
	interval := s.workers.CrawlInterval(ctx)
	if interval <= 0 {
		interval = 24 * time.Hour
	}
	ticker := time.NewTicker(interval)
	defer ticker.Stop()
	slog.Info("scheduler: crawl interval configured", "interval", interval)

	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			slog.Info("scheduler: daily crawl triggered")
			s.runCrawl(ctx)
		case <-s.runNowCh:
			slog.Info("scheduler: manual crawl triggered")
			s.runCrawl(ctx)
		case <-s.backfillNowCh:
			slog.Info("scheduler: manual arXiv backfill triggered")
			s.runArxivBackfill(ctx)
		case <-s.aclBackfillCh:
			slog.Info("scheduler: manual ACL backfill triggered")
			s.runACLBackfill(ctx)
		}
	}
}

func (s *Scheduler) runCrawl(ctx context.Context) {
	s.crawlMu.Lock()
	if s.crawlRunning {
		s.crawlMu.Unlock()
		slog.Info("scheduler: crawl already running, skipping")
		return
	}
	s.crawlRunning = true
	s.crawlMu.Unlock()

	defer func() {
		s.crawlMu.Lock()
		s.crawlRunning = false
		s.crawlMu.Unlock()
	}()

	n, err := s.workers.FetchAndInsert(ctx)
	if err != nil {
		slog.Error("scheduler: crawl failed", "err", err)
		return
	}
	slog.Info("scheduler: crawl complete", "new", n)
	if n > 0 {
		s.signal(s.enrichTrigger)
	}
}

func (s *Scheduler) runArxivBackfill(ctx context.Context) {
	s.crawlMu.Lock()
	if s.crawlRunning {
		s.crawlMu.Unlock()
		slog.Info("scheduler: crawl/backfill already running, skipping backfill")
		return
	}
	s.crawlRunning = true
	s.crawlMu.Unlock()

	defer func() {
		s.crawlMu.Lock()
		s.crawlRunning = false
		s.crawlMu.Unlock()
	}()

	n, err := s.workers.BackfillArxiv(ctx)
	if err != nil {
		slog.Error("scheduler: arXiv backfill failed", "err", err)
		return
	}
	slog.Info("scheduler: arXiv backfill complete", "new", n)
	if n > 0 {
		s.signal(s.enrichTrigger)
	}
}

func (s *Scheduler) runACLBackfill(ctx context.Context) {
	s.crawlMu.Lock()
	if s.crawlRunning {
		s.crawlMu.Unlock()
		slog.Info("scheduler: crawl/backfill already running, skipping backfill")
		return
	}
	s.crawlRunning = true
	s.crawlMu.Unlock()

	defer func() {
		s.crawlMu.Lock()
		s.crawlRunning = false
		s.crawlMu.Unlock()
	}()

	n, err := s.workers.BackfillACL(ctx)
	if err != nil {
		slog.Error("scheduler: ACL backfill failed", "err", err)
		return
	}
	slog.Info("scheduler: ACL backfill complete", "new", n)
	if n > 0 {
		s.signal(s.enrichTrigger)
	}
}

func (s *Scheduler) enrichWorker(ctx context.Context) {
	interval := s.workers.EnrichInterval(ctx)
	if interval <= 0 {
		interval = 2 * time.Minute
	}
	ticker := time.NewTicker(interval)
	defer ticker.Stop()
	slog.Info("scheduler: enrich interval configured", "interval", interval)

	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			s.runEnrich(ctx)
		case <-s.enrichTrigger:
			s.runEnrich(ctx)
		}
	}
}

func (s *Scheduler) runEnrich(ctx context.Context) {
	count, hasMore, err := s.workers.StageEnrich(ctx)
	if err != nil {
		slog.Error("scheduler: enrich failed", "err", err)
		return
	}
	if count > 0 {
		s.signal(s.embedTrigger)
		s.signal(s.scoresTrigger)
		// Only chain immediately when making progress; otherwise let the
		// fallback ticker handle the retry to avoid a hot busy-loop.
		if hasMore {
			s.signal(s.enrichTrigger)
		}
	}
}

func (s *Scheduler) embedWorker(ctx context.Context) {
	interval := s.workers.EmbedInterval(ctx)
	if interval <= 0 {
		interval = 2 * time.Minute
	}
	ticker := time.NewTicker(interval)
	defer ticker.Stop()
	slog.Info("scheduler: embed interval configured", "interval", interval)

	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			s.runEmbed(ctx)
		case <-s.embedTrigger:
			s.runEmbed(ctx)
		}
	}
}

func (s *Scheduler) runEmbed(ctx context.Context) {
	hasMore, err := s.workers.StageEmbed(ctx)
	if err != nil {
		slog.Error("scheduler: embed failed", "err", err)
		return
	}
	if hasMore {
		s.signal(s.embedTrigger)
	}
}

func (s *Scheduler) refreshWorker(ctx context.Context) {
	// Fire nightly at 02:00 UTC. Wait until the next 02:00 rather than firing
	// immediately on startup.
	now := time.Now().UTC()
	next := time.Date(now.Year(), now.Month(), now.Day(), 2, 0, 0, 0, time.UTC)
	if !now.Before(next) {
		next = next.Add(24 * time.Hour)
	}
	timer := time.NewTimer(time.Until(next))

	for {
		select {
		case <-ctx.Done():
			timer.Stop()
			return
		case <-timer.C:
			timer.Reset(24 * time.Hour)
			slog.Info("scheduler: running nightly refresh")
			s.workers.RefreshStale(ctx)
		}
	}
}

func (s *Scheduler) scoresWorker(ctx context.Context) {
	ticker := time.NewTicker(24 * time.Hour)
	defer ticker.Stop()

	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			s.workers.UpdateScores(ctx)
		case <-s.scoresTrigger:
			s.workers.UpdateScores(ctx)
		}
	}
}
