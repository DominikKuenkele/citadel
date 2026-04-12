// Package openalex enriches paper metadata using the OpenAlex REST API.
//
// Key behaviours:
//   - Looks up arXiv papers via canonical DOI: https://doi.org/10.48550/arxiv.{arxiv_id}
//   - Looks up ACL papers via: https://doi.org/10.18653/v1/{acl_id}
//   - DOI-batched requests respecting maxFilterBytes byte budget
//   - Rate-limit retry on HTTP 429 using X-RateLimit-Reset / Retry-After headers
//   - Author h-index batched from /authors with position-weighted aggregation
//   - Author data cached via AuthorCacher with configurable TTL
package openalex

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"log/slog"
	"math"
	"net/http"
	"net/url"
	"strings"
	"time"

	"github.com/dominikkuenkele/citadel/backend/internal/infrastructure/db"
	"github.com/dominikkuenkele/citadel/backend/internal/model"
)

const (
	oaBase         = "https://api.openalex.org"
	maxFilterBytes = 3000
	batchSize      = 100
	maxRetries     = 5
	rateLimitDelay = 120 * time.Millisecond
	minSleepOn429  = 1 * time.Second
)

// Client wraps an HTTP client with OpenAlex API credentials and an author cache.
type Client struct {
	http    *http.Client
	apiKey  string
	authors db.AuthorCacher
}

// New creates a new OpenAlex client. The authors cache is used to avoid
// redundant API calls for author h-indexes; pass nil to disable caching.
func New(apiKey string, authors db.AuthorCacher) *Client {
	return &Client{
		http:    &http.Client{Timeout: 30 * time.Second},
		apiKey:  apiKey,
		authors: authors,
	}
}

// EnrichArxiv enriches a list of bare arXiv IDs (no version suffix).
// Returns map[arxivID -> EnrichmentResult].
func (c *Client) EnrichArxiv(
	ctx context.Context,
	arxivIDs []string,
	venueScores map[string]float32,
	tier1Keywords, tier2Keywords []string,
	authorRefreshDays int,
) (map[string]*model.EnrichmentResult, error) {
	if len(arxivIDs) == 0 {
		return nil, nil
	}
	doiToKey := make(map[string]string, len(arxivIDs))
	dois := make([]string, 0, len(arxivIDs))
	for _, id := range arxivIDs {
		clean := stripVersion(strings.ToLower(id))
		doi := "https://doi.org/10.48550/arxiv." + clean
		doiToKey[doi] = clean
		dois = append(dois, doi)
	}
	return c.enrichByDOIs(ctx, dois, doiToKey, venueScores, tier1Keywords, tier2Keywords, authorRefreshDays)
}

// EnrichByIDMap enriches source-agnostic lookup-keyed papers.
// idMap: {dbPaperID -> "DOI:<doi>" | "ACL:<acl_id>" | "ARXIV:<arxiv_id>"}
func (c *Client) EnrichByIDMap(
	ctx context.Context,
	idMap map[string]string,
	venueScores map[string]float32,
	tier1Keywords, tier2Keywords []string,
	authorRefreshDays int,
) (map[string]*model.EnrichmentResult, error) {
	if len(idMap) == 0 {
		return nil, nil
	}
	doiToDBID := make(map[string]string, len(idMap))
	dois := make([]string, 0, len(idMap))
	for dbID, raw := range idMap {
		var doi string
		switch {
		case strings.HasPrefix(raw, "DOI:"):
			s := strings.TrimPrefix(raw, "DOI:")
			if !strings.HasPrefix(s, "https://doi.org/") {
				s = "https://doi.org/" + s
			}
			doi = strings.ToLower(s)
		case strings.HasPrefix(raw, "ACL:"):
			aclID := strings.TrimPrefix(raw, "ACL:")
			doi = strings.ToLower("https://doi.org/10.18653/v1/" + aclID)
		case strings.HasPrefix(raw, "ARXIV:"):
			arxivID := strings.TrimPrefix(raw, "ARXIV:")
			arxivID = stripVersion(strings.ToLower(arxivID))
			doi = "https://doi.org/10.48550/arxiv." + arxivID
		default:
			continue
		}
		doiToDBID[doi] = dbID
		dois = append(dois, doi)
	}
	return c.enrichByDOIs(ctx, dois, doiToDBID, venueScores, tier1Keywords, tier2Keywords, authorRefreshDays)
}

func (c *Client) enrichByDOIs(
	ctx context.Context,
	dois []string,
	doiToKey map[string]string,
	venueScores map[string]float32,
	tier1Keywords, tier2Keywords []string,
	authorRefreshDays int,
) (map[string]*model.EnrichmentResult, error) {
	results := map[string]*model.EnrichmentResult{}
	paperAuthorIDs := map[string][]string{}
	var allAuthorIDs []string

	for _, batch := range doiBatches(dois) {
		params := c.baseParams()
		params["select"] = "id,doi,cited_by_count,primary_location,authorships"
		params["per_page"] = fmt.Sprintf("%d", len(batch)+5)
		params["filter"] = "doi:" + strings.Join(batch, "|")

		slog.Debug("openalex: DOI batch request",
			"batch_size", len(batch),
			"filter_sample", fmt.Sprintf("doi:%s|%s|...", batch[0], func() string {
				if len(batch) > 1 {
					return batch[1]
				}
				return ""
			}()),
		)

		var resp struct {
			Results []oaWork `json:"results"`
		}
		if err := c.getJSON(ctx, oaBase+"/works", params, &resp); err != nil {
			return results, err
		}
		matchedInBatch := 0
		returnedDois := make([]string, 0, len(resp.Results))
		for _, w := range resp.Results {
			doiLower := strings.ToLower(strings.TrimSpace(w.DOI))
			returnedDois = append(returnedDois, doiLower)
			key, ok := doiToKey[doiLower]
			if !ok {
				continue
			}
			matchedInBatch++
			r := &model.EnrichmentResult{CitationCount: w.CitedByCount}
			if vname, vtier, visPR := resolveVenueFromSource(w.PrimaryLocation.Source, venueScores, tier1Keywords, tier2Keywords); vname != "" {
				r.Venue = &vname
				normalized := strings.ToLower(vname)
				if len(normalized) > 60 {
					normalized = normalized[:60]
				}
				r.VenueNormalized = &normalized
				r.VenueTier = float64(vtier)
				r.IsPeerReviewed = visPR
			}
			authorIDs := extractAuthorIDs(w.Authorships)
			results[key] = r
			paperAuthorIDs[key] = authorIDs
			allAuthorIDs = append(allAuthorIDs, authorIDs...)
		}
		if matchedInBatch < len(batch) {
			missing := missingRequestedDOIs(batch, returnedDois)
			requestedSample := sampleStrings(batch, 5)
			slog.Warn("openalex: DOI batch incomplete",
				"requested", len(batch),
				"matched", matchedInBatch,
				"returned", len(resp.Results),
				"sample_requested", strings.Join(requestedSample, ", "),
				"sample_missing", strings.Join(sampleStrings(missing, 5), ", "),
				"sample_returned", strings.Join(sampleStrings(returnedDois, 5), ", "),
			)
		}

		select {
		case <-ctx.Done():
			return results, ctx.Err()
		case <-time.After(rateLimitDelay):
		}
	}

	// Second pass: author h-indexes.
	hindexMap, err := c.fetchAuthorHindexes(ctx, dedup(allAuthorIDs), authorRefreshDays)
	if err == nil {
		for key, aids := range paperAuthorIDs {
			if r, ok := results[key]; ok {
				r.MaxAuthorHindex = positionWeightedHindex(aids, hindexMap)
			}
		}
	}
	return results, nil
}

// ── Author h-index ────────────────────────────────────────────────────────────

func (c *Client) fetchAuthorHindexes(
	ctx context.Context,
	authorIDs []string,
	refreshDays int,
) (map[string]int, error) {
	if len(authorIDs) == 0 {
		return nil, nil
	}

	cutoff := time.Now().AddDate(0, 0, -refreshDays)
	cached, toFetch, _ := c.authors.GetCachedAuthors(ctx, authorIDs, cutoff)
	result := cached

	if len(toFetch) == 0 {
		return result, nil
	}

	fresh := map[string]int{}
	for len(toFetch) > 0 {
		end := batchSize
		if end > len(toFetch) {
			end = len(toFetch)
		}
		batch := toFetch[:end]
		toFetch = toFetch[end:]

		params := c.baseParams()
		params["select"] = "id,summary_stats"
		params["per_page"] = fmt.Sprintf("%d", len(batch)+5)
		params["filter"] = "openalex:" + strings.Join(batch, "|")

		var resp struct {
			Results []struct {
				ID           string `json:"id"`
				SummaryStats *struct {
					HIndex int `json:"h_index"`
				} `json:"summary_stats"`
			} `json:"results"`
		}
		if err := c.getJSON(ctx, oaBase+"/authors", params, &resp); err != nil {
			continue
		}
		for _, item := range resp.Results {
			shortID := strings.TrimPrefix(item.ID, "https://openalex.org/")
			h := 0
			if item.SummaryStats != nil {
				h = item.SummaryStats.HIndex
			}
			fresh[shortID] = h
		}

		select {
		case <-ctx.Done():
			return result, ctx.Err()
		case <-time.After(rateLimitDelay):
		}
	}

	if len(fresh) > 0 {
		now := time.Now().UTC()
		_ = c.authors.UpsertAuthors(ctx, fresh, now)
	}
	for k, v := range fresh {
		result[k] = v
	}
	return result, nil
}

// ── HTTP helper ───────────────────────────────────────────────────────────────

func (c *Client) getJSON(ctx context.Context, baseURL string, params map[string]string, dest any) error {
	q := url.Values{}
	for k, v := range params {
		q.Set(k, v)
	}
	reqURL := baseURL + "?" + q.Encode()

	var lastErr error
	for attempt := 0; attempt < maxRetries; attempt++ {
		if attempt > 0 {
			delay := time.Duration(math.Pow(2, float64(attempt))) * time.Second
			select {
			case <-ctx.Done():
				return ctx.Err()
			case <-time.After(delay):
			}
		}
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, reqURL, nil)
		if err != nil {
			return fmt.Errorf("openalex: bad request: %w", err)
		}
		req.Header.Set("User-Agent", "citadel/go")

		resp, err := c.http.Do(req)
		if err != nil {
			lastErr = fmt.Errorf("openalex HTTP: %w", err)
			continue
		}
		body, _ := io.ReadAll(io.LimitReader(resp.Body, 4<<20))
		resp.Body.Close()

		switch resp.StatusCode {
		case http.StatusOK:
			return json.Unmarshal(body, dest)
		case http.StatusNotFound:
			return nil
		case http.StatusTooManyRequests:
			delay := minSleepOn429
			for _, hdr := range []string{"X-RateLimit-Reset", "Retry-After"} {
				if s := resp.Header.Get(hdr); s != "" {
					var secs int64
					if _, err := fmt.Sscanf(s, "%d", &secs); err == nil && secs > 0 {
						delay = time.Duration(secs) * time.Second
					}
					break
				}
			}
			select {
			case <-ctx.Done():
				return ctx.Err()
			case <-time.After(delay):
			}
		default:
			n := len(body)
			if n > 200 {
				n = 200
			}
			lastErr = fmt.Errorf("openalex HTTP %d: %s", resp.StatusCode, string(body[:n]))
		}
	}
	return lastErr
}

func (c *Client) baseParams() map[string]string {
	p := map[string]string{}
	if c.apiKey != "" {
		p["api_key"] = c.apiKey
	}
	return p
}

// ── OpenAlex JSON types ───────────────────────────────────────────────────────

type oaWork struct {
	ID           string `json:"id"`
	DOI          string `json:"doi"`
	CitedByCount int    `json:"cited_by_count"`
	Authorships  []struct {
		Author struct {
			ID          string `json:"id"`
			DisplayName string `json:"display_name"`
		} `json:"author"`
	} `json:"authorships"`
	PrimaryLocation struct {
		Source *struct {
			ID          string `json:"id"`
			DisplayName string `json:"display_name"`
			Type        string `json:"type"`
		} `json:"source"`
	} `json:"primary_location"`
}

// ── Venue resolution ──────────────────────────────────────────────────────────

func resolveVenueFromSource(src *struct {
	ID          string `json:"id"`
	DisplayName string `json:"display_name"`
	Type        string `json:"type"`
}, scores map[string]float32, kw1, kw2 []string) (name string, tier float32, isPR bool) {
	if src == nil || src.DisplayName == "" {
		return "", 0, false
	}
	name = strings.TrimSpace(src.DisplayName)
	lower := strings.ToLower(name)
	for k, v := range scores {
		if strings.Contains(lower, strings.ToLower(k)) {
			return name, v, v >= 0.4
		}
	}
	for _, kw := range kw1 {
		if strings.Contains(lower, strings.ToLower(kw)) {
			return name, 1.0, true
		}
	}
	for _, kw := range kw2 {
		if strings.Contains(lower, strings.ToLower(kw)) {
			return name, 0.7, true
		}
	}
	return name, 0.3, true
}

// ── Misc helpers ──────────────────────────────────────────────────────────────

func doiBatches(dois []string) [][]string {
	var batches [][]string
	var current []string
	currentBytes := 6
	for _, doi := range dois {
		encoded := len(url.QueryEscape(doi))
		sep := 3
		if len(current) == 0 {
			sep = 0
		}
		if len(current) > 0 && (currentBytes+sep+encoded > maxFilterBytes || len(current) >= batchSize) {
			batches = append(batches, current)
			current = []string{doi}
			currentBytes = 6 + encoded
		} else {
			current = append(current, doi)
			currentBytes += sep + encoded
		}
	}
	if len(current) > 0 {
		batches = append(batches, current)
	}
	return batches
}

func extractAuthorIDs(authorships []struct {
	Author struct {
		ID          string `json:"id"`
		DisplayName string `json:"display_name"`
	} `json:"author"`
}) []string {
	ids := make([]string, 0, len(authorships))
	for _, a := range authorships {
		short := strings.TrimPrefix(a.Author.ID, "https://openalex.org/")
		if short != "" {
			ids = append(ids, short)
		}
	}
	return ids
}

func positionWeightedHindex(ids []string, hmap map[string]int) int {
	if len(ids) == 0 {
		return 0
	}
	n := len(ids)
	totalW, weighted := 0.0, 0.0
	for i, id := range ids {
		var w float64
		switch {
		case i == 0:
			w = 1.0
		case i == n-1:
			w = 0.8
		default:
			w = 0.4
		}
		totalW += w
		weighted += w * float64(hmap[id])
	}
	if totalW == 0 {
		return 0
	}
	return int(math.Round(weighted / totalW))
}

func dedup(s []string) []string {
	seen := map[string]bool{}
	out := make([]string, 0, len(s))
	for _, v := range s {
		if !seen[v] {
			seen[v] = true
			out = append(out, v)
		}
	}
	return out
}

func stripVersion(id string) string {
	if v := strings.LastIndex(id, "v"); v > 0 {
		suffix := id[v+1:]
		for _, ch := range suffix {
			if ch < '0' || ch > '9' {
				return id
			}
		}
		if len(suffix) > 0 {
			return id[:v]
		}
	}
	return id
}

func missingRequestedDOIs(requested, returned []string) []string {
	returnedSet := make(map[string]struct{}, len(returned))
	for _, doi := range returned {
		returnedSet[doi] = struct{}{}
	}
	missing := make([]string, 0)
	for _, doi := range requested {
		if _, ok := returnedSet[strings.ToLower(doi)]; !ok {
			missing = append(missing, doi)
		}
	}
	return missing
}

func sampleStrings(items []string, n int) []string {
	if len(items) <= n {
		return items
	}
	return items[:n]
}
