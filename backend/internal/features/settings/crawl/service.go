package crawl

import (
	"context"
	"strings"

	"github.com/dominikkuenkele/citadel/backend/internal/features/settings"
)

// TriggerCrawlCommand starts an immediate crawl run.
type TriggerCrawlCommand struct {
	Scheduler settings.CrawlScheduler
}

// Result of a crawl trigger.
type CrawlTriggerResult struct {
	Started bool
	Message string
}

// Execute triggers the crawl.
func (c *TriggerCrawlCommand) Execute(ctx context.Context) CrawlTriggerResult {
	msg := "crawl started"
	started := c.Scheduler.RunNow(ctx)
	if !started {
		msg = "crawl already running"
	}
	return CrawlTriggerResult{
		Started: started,
		Message: msg,
	}
}

// GetCrawlStatusQuery fetches crawl status.
type GetCrawlStatusQuery struct {
	Scheduler settings.CrawlScheduler
}

// CrawlStatus describes scheduler state.
type CrawlStatus struct {
	Running bool
}

// Execute fetches crawl status.
func (q *GetCrawlStatusQuery) Execute(ctx context.Context) CrawlStatus {
	return CrawlStatus{Running: q.Scheduler.IsRunning()}
}

// ReloadACLCollectionCommand schedules a collection for explicit ACL reload.
type ReloadACLCollectionCommand struct {
	CollectionID string
	TriggerNow   bool
	Scheduler    settings.CrawlScheduler
	Repository   settings.CommandRepository
}

// ReloadACLCollectionResult reports queue/trigger outcome.
type ReloadACLCollectionResult struct {
	Accepted bool
	Message  string
}

// Execute schedules the collection reload and optionally triggers crawl.
func (c *ReloadACLCollectionCommand) Execute(ctx context.Context) ReloadACLCollectionResult {
	id := strings.TrimSpace(c.CollectionID)
	if id == "" {
		return ReloadACLCollectionResult{Accepted: false, Message: "collection_id is required"}
	}

	if err := c.Repository.ReloadACLCollection(ctx, id); err != nil {
		return ReloadACLCollectionResult{Accepted: false, Message: "failed to schedule collection reload"}
	}

	if c.TriggerNow {
		started := c.Scheduler.RunNow(ctx)
		if started {
			return ReloadACLCollectionResult{Accepted: true, Message: "collection scheduled and crawl triggered"}
		}
		return ReloadACLCollectionResult{Accepted: true, Message: "collection scheduled; crawl already running"}
	}

	return ReloadACLCollectionResult{Accepted: true, Message: "collection scheduled"}
}
