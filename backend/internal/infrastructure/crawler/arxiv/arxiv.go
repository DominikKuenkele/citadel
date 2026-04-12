// Package arxiv crawls new papers from the arXiv Atom API feed.
package arxiv

import (
	"context"
	"fmt"
	"net/url"
	"strings"

	"github.com/dominikkuenkele/citadel/backend/internal/model"
	"github.com/mmcdole/gofeed"
)

const (
	apiQueryBase            = "https://export.arxiv.org/api/query"
	incrementalMaxResults   = 1000
	defaultBackfillPageSize = 1000
)

// Fetch downloads the arXiv Atom API feed for the given categories and returns
// new PaperData entries.
func Fetch(ctx context.Context, categories []string) ([]*model.PaperData, error) {
	var papers []*model.PaperData
	seen := map[string]bool{}

	for _, cat := range categories {
		batch, err := FetchCategoryPage(ctx, cat, 0, incrementalMaxResults)
		if err != nil {
			return nil, fmt.Errorf("arxiv fetch %s: %w", cat, err)
		}

		for _, p := range batch {
			if p.ArxivID == nil || *p.ArxivID == "" {
				continue
			}
			if seen[*p.ArxivID] {
				continue
			}
			seen[*p.ArxivID] = true
			papers = append(papers, p)
		}
	}
	return papers, nil
}

// DefaultBackfillPageSize returns the default max_results used for arXiv backfill paging.
func DefaultBackfillPageSize() int {
	return defaultBackfillPageSize
}

// FetchCategoryPage fetches a single paginated arXiv Atom page for one category.
func FetchCategoryPage(ctx context.Context, category string, start, maxResults int) ([]*model.PaperData, error) {
	if maxResults <= 0 {
		maxResults = defaultBackfillPageSize
	}
	parser := gofeed.NewParser()
	feedURL := fmt.Sprintf(
		"%s?search_query=cat:%s&start=%d&max_results=%d&sortBy=submittedDate&sortOrder=descending",
		apiQueryBase,
		url.QueryEscape(category),
		start,
		maxResults,
	)
	feed, err := parser.ParseURLWithContext(feedURL, ctx)
	if err != nil {
		return nil, err
	}

	papers := make([]*model.PaperData, 0, len(feed.Items))
	for _, item := range feed.Items {
		arxivID := extractArxivIDFromItem(item)
		if arxivID == "" {
			continue
		}

		p := itemToPaper(item, arxivID, category)
		papers = append(papers, p)
	}
	return papers, nil
}

func extractArxivIDFromItem(item *gofeed.Item) string {
	if item == nil {
		return ""
	}
	if id := extractArxivID(item.GUID); id != "" {
		return id
	}
	if id := extractArxivID(item.Link); id != "" {
		return id
	}
	return ""
}

func itemToPaper(item *gofeed.Item, arxivID, category string) *model.PaperData {
	p := &model.PaperData{
		ID:             "arxiv:" + arxivID,
		ArxivID:        &arxivID,
		Title:          strings.TrimSpace(item.Title),
		DatePrecision:  "day",
		IsPeerReviewed: false,
	}

	// URL: use the link field; fall back to constructing from ID.
	if item.Link != "" {
		p.URL = item.Link
	} else {
		p.URL = "https://arxiv.org/abs/" + arxivID
	}

	// Abstract / description.
	if item.Description != "" {
		if abstract := cleanAbstract(item.Description); abstract != "" {
			p.Abstract = &abstract
		}
	}

	// Authors.
	if len(item.Authors) > 0 {
		names := make([]string, len(item.Authors))
		for i, a := range item.Authors {
			names[i] = a.Name
		}
		authors := strings.Join(names, ", ")
		p.Authors = &authors
	}

	// Published date.
	if item.PublishedParsed != nil {
		t := item.PublishedParsed.UTC()
		p.PublishedDate = &t
	} else if item.UpdatedParsed != nil {
		t := item.UpdatedParsed.UTC()
		p.PublishedDate = &t
	}

	// Category from feed.
	if category != "" {
		p.Categories = category
	}

	return p
}

// extractArxivID strips "http://arxiv.org/abs/oai:arxiv.org:XXXX.YYYYvN" → "XXXX.YYYY"
// and also strips the version suffix from plain IDs.
func extractArxivID(raw string) string {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return ""
	}
	// Remove URL prefix.
	raw = strings.TrimPrefix(raw, "http://arxiv.org/abs/")
	raw = strings.TrimPrefix(raw, "https://arxiv.org/abs/")
	// Lowercase for consistency (arXiv feed uses "oai:arXiv.org:" with capital X).
	raw = strings.ToLower(raw)
	// Strip OAI prefix if present (e.g., "oai:arxiv.org:2604.07125" → "2604.07125")
	raw = strings.TrimPrefix(raw, "oai:arxiv.org:")
	// Strip version suffix (e.g. v2).
	if i := strings.LastIndex(raw, "v"); i > 0 {
		candidate := raw[:i]
		// Ensure the character before "v" is a digit.
		if len(candidate) > 0 && candidate[len(candidate)-1] >= '0' && candidate[len(candidate)-1] <= '9' {
			return candidate
		}
	}
	return raw
}

// cleanAbstract removes arXiv feed metadata prelude (ID / announce type) and
// normalizes whitespace so only the paper abstract is stored.
func cleanAbstract(raw string) string {
	text := strings.TrimSpace(raw)
	if text == "" {
		return ""
	}

	lower := strings.ToLower(text)
	if i := strings.Index(lower, "abstract:"); i >= 0 && i <= 300 {
		text = text[i+len("abstract:"):]
	}

	// Collapse all line breaks and repeated whitespace into single spaces.
	return strings.Join(strings.Fields(text), " ")
}
