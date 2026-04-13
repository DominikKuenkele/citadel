package db

import (
	"context"
	"database/sql"
	"fmt"
	"regexp"
	"strings"
	"time"

	"github.com/dominikkuenkele/citadel/backend/internal/application"
	"github.com/dominikkuenkele/citadel/backend/internal/application/userctx"
	featurespapers "github.com/dominikkuenkele/citadel/backend/internal/features/papers"
	"github.com/dominikkuenkele/citadel/backend/internal/model"
	"github.com/lib/pq"
)

// nonWordRe strips characters that are invalid inside a tsquery lexeme.
var nonWordRe = regexp.MustCompile(`[^\p{L}\p{N}_-]`)

// buildSearchTSQuery converts a user search string into a prefix tsquery
// expression suitable for to_tsquery('simple', ...).
// Each whitespace-separated token becomes "token:*" joined with " & ".
// Returns "" if no valid tokens remain after sanitisation.
func buildSearchTSQuery(q string) string {
	tokens := strings.Fields(q)
	parts := make([]string, 0, len(tokens))
	for _, t := range tokens {
		clean := nonWordRe.ReplaceAllString(t, "")
		if clean != "" {
			parts = append(parts, strings.ToLower(clean)+":*")
		}
	}
	return strings.Join(parts, " & ")
}

const stableScoreUpdateBatchSize = 1000
const postgresMaxParams = 65535

func maxRowsPerInsert(colsPerRow int) int {
	if colsPerRow <= 0 {
		return 1
	}
	rows := postgresMaxParams / colsPerRow
	if rows < 1 {
		return 1
	}
	return rows
}

// paperColumns is the canonical column list used in SELECT queries.
const paperColumns = `
p.id, p.arxiv_id, p.doi, p.title, p.abstract, p.authors, p.published_date, p.date_precision,
r.venue, r.venue_normalized, r.venue_tier, r.citation_count, r.influential_citation_count,
r.max_author_hindex, p.categories, p.url,
r.score_citations, r.score_venue, r.score_author, r.score_static,
r.is_peer_reviewed,
COALESCE(ub.paper_id IS NOT NULL, FALSE) AS bookmarked,
COALESCE(us.paper_id IS NOT NULL, FALSE) AS starred,
COALESCE(ups.hidden, FALSE) AS hidden, ups.read_at,
r.abstract_embedding::text,
r.enriched_at, r.enrich_tried_at, r.enrich_error, r.enrich_retry_count,
r.embed_tried_at, r.embed_error`

// rankedPaperColumns is like paperColumns but omits the embedding — the
// abstract_embedding column is only needed for similarity look-ups, not for
// the ranked feed. Excluding it avoids reading ~1.5 kB of binary data per row
// on every list request.
const rankedPaperColumns = `
p.id, p.arxiv_id, p.doi, p.title, p.abstract, p.authors, p.published_date, p.date_precision,
r.venue, r.venue_normalized, r.venue_tier, r.citation_count, r.influential_citation_count,
r.max_author_hindex, p.categories, p.url,
r.score_citations, r.score_venue, r.score_author, r.score_static,
r.is_peer_reviewed,
COALESCE(ub.paper_id IS NOT NULL, FALSE) AS bookmarked,
COALESCE(us.paper_id IS NOT NULL, FALSE) AS starred,
COALESCE(ups.hidden, FALSE) AS hidden, ups.read_at,
r.enriched_at, r.enrich_tried_at, r.enrich_error, r.enrich_retry_count,
r.embed_tried_at, r.embed_error`

func paperJoinForUser(userIDArgPos int) string {
	return fmt.Sprintf(`FROM papers p
JOIN paper_runtime r ON r.paper_id = p.id
LEFT JOIN user_paper_bookmarks ub ON ub.paper_id = p.id AND ub.user_id = $%d
LEFT JOIN user_paper_stars us ON us.paper_id = p.id AND us.user_id = $%d
LEFT JOIN user_paper_state ups ON ups.paper_id = p.id AND ups.user_id = $%d`, userIDArgPos, userIDArgPos, userIDArgPos)
}

func scanPaper(row rowScanner) (*model.Paper, error) {
	var p model.Paper
	var embeddingText sql.NullString
	err := row.Scan(paperScanTargets(&p, &embeddingText)...)
	if err == sql.ErrNoRows {
		return nil, nil
	}
	if err != nil {
		return nil, fmt.Errorf("scanPaper: %w", err)
	}
	if embeddingText.Valid {
		embedding, err := application.Float32sFromVectorText(embeddingText.String)
		if err != nil {
			return nil, fmt.Errorf("scanPaper embedding: %w", err)
		}
		p.AbstractEmbedding = embedding
	}
	return &p, nil
}

func paperScanTargets(p *model.Paper, embeddingText *sql.NullString) []any {
	return []any{
		&p.ID, &p.ArxivID, &p.DOI, &p.Title, &p.Abstract, &p.Authors,
		&p.PublishedDate, &p.DatePrecision,
		&p.Venue, &p.VenueNormalized, &p.VenueTier,
		&p.CitationCount, &p.InfluentialCitationCount, &p.MaxAuthorHindex,
		&p.Categories, &p.URL,
		&p.ScoreCitations, &p.ScoreVenue, &p.ScoreAuthor, &p.ScoreStatic,
		&p.IsPeerReviewed, &p.Bookmarked, &p.Starred, &p.Hidden, &p.ReadAt,
		embeddingText,
		&p.EnrichedAt, &p.EnrichTriedAt, &p.EnrichError, &p.EnrichRetryCount,
		&p.EmbedTriedAt, &p.EmbedError,
	}
}

func rankedPaperScanTargets(p *model.Paper) []any {
	return []any{
		&p.ID, &p.ArxivID, &p.DOI, &p.Title, &p.Abstract, &p.Authors,
		&p.PublishedDate, &p.DatePrecision,
		&p.Venue, &p.VenueNormalized, &p.VenueTier,
		&p.CitationCount, &p.InfluentialCitationCount, &p.MaxAuthorHindex,
		&p.Categories, &p.URL,
		&p.ScoreCitations, &p.ScoreVenue, &p.ScoreAuthor, &p.ScoreStatic,
		&p.IsPeerReviewed, &p.Bookmarked, &p.Starred, &p.Hidden, &p.ReadAt,
		&p.EnrichedAt, &p.EnrichTriedAt, &p.EnrichError, &p.EnrichRetryCount,
		&p.EmbedTriedAt, &p.EmbedError,
	}
}

// ── Read queries ──────────────────────────────────────────────────────────────

func (s *Store) GetPaper(ctx context.Context, id string) (*model.Paper, error) {
	userID := userctx.UserIDFromContext(ctx)
	return scanPaper(s.db.QueryRowContext(ctx,
		`SELECT `+paperColumns+` `+paperJoinForUser(2)+` WHERE p.id = $1`, id, userID))
}

func (s *Store) ListPapersForScoring(ctx context.Context) ([]*model.Paper, error) {
	rows, err := s.db.QueryContext(ctx, `
SELECT p.id, r.venue_tier, r.citation_count, r.max_author_hindex
FROM papers p
JOIN paper_runtime r ON r.paper_id = p.id`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	out := make([]*model.Paper, 0)
	for rows.Next() {
		p := &model.Paper{}
		if err := rows.Scan(&p.ID, &p.VenueTier, &p.CitationCount, &p.MaxAuthorHindex); err != nil {
			return nil, err
		}
		out = append(out, p)
	}
	return out, rows.Err()
}

func (s *Store) ListPapersRanked(ctx context.Context, params featurespapers.RankedListParams) ([]featurespapers.RankedPaper, error) {
	userID := userctx.UserIDFromContext(ctx)

	if params.Page < 1 {
		params.Page = 1
	}
	if params.PageSize < 1 {
		params.PageSize = 20
	}

	conds := make([]string, 0, 8)
	args := make([]any, 1, 20)
	args[0] = userID
	n := 2
	if params.PeerReviewedOnly {
		conds = append(conds, fmt.Sprintf("r.is_peer_reviewed = $%d", n))
		args = append(args, true)
		n++
	}
	if !params.IncludeHidden {
		conds = append(conds, fmt.Sprintf("COALESCE(ups.hidden, FALSE) = $%d", n))
		args = append(args, false)
		n++
	}
	if params.StarredOnly {
		conds = append(conds, "us.paper_id IS NOT NULL")
	}
	if params.Q != "" {
		if tsq := buildSearchTSQuery(params.Q); tsq != "" {
			conds = append(conds, fmt.Sprintf("p.search_document @@ to_tsquery('simple', $%d)", n))
			args = append(args, tsq)
			n++
		}
	}
	if params.DateFrom != nil {
		conds = append(conds, fmt.Sprintf("p.published_date >= $%d", n))
		args = append(args, params.DateFrom)
		n++
	}
	if params.DateTo != nil {
		conds = append(conds, fmt.Sprintf("p.published_date <= $%d", n))
		args = append(args, params.DateTo)
		n++
	}
	if len(params.Venues) > 0 {
		conds = append(conds, fmt.Sprintf("r.venue_normalized = ANY($%d)", n))
		args = append(args, pq.Array(params.Venues))
		n++
	}
	if len(params.Authors) > 0 {
		authorParts := make([]string, len(params.Authors))
		for i, a := range params.Authors {
			authorParts[i] = fmt.Sprintf("p.authors ILIKE $%d", n)
			args = append(args, "%"+a+"%")
			n++
		}
		conds = append(conds, "("+strings.Join(authorParts, " OR ")+")")
	}

	where := ""
	if len(conds) > 0 {
		where = "WHERE " + strings.Join(conds, " AND ")
	}

	useSemantic := len(params.QueryEmbedding) > 0
	queryVectorLiteral := application.ZeroVectorLiteral(384)
	if useSemantic {
		queryVectorLiteral = application.VectorLiteral(params.QueryEmbedding)
	}
	args = append(args,
		useSemantic,
		queryVectorLiteral,
		params.Weights.Keyword,
		params.Weights.Recency,
		params.Weights.Velocity,
		params.MinScore,
		params.PageSize,
		(params.Page-1)*params.PageSize,
	)
	useSemanticIdx := n
	vectorIdx := n + 1
	weightKeywordIdx := n + 2
	weightRecencyIdx := n + 3
	weightVelocityIdx := n + 4
	minScoreIdx := n + 5
	limitIdx := n + 6
	offsetIdx := n + 7

	// Build ORDER BY clause based on sort params
	sortDir := "DESC"
	if strings.ToLower(params.SortDir) == "asc" {
		sortDir = "ASC"
	}
	var orderBy string
	switch params.SortBy {
	case "published_date":
		orderBy = fmt.Sprintf("published_date %s NULLS LAST, runtime_total DESC, id ASC", sortDir)
	case "citations":
		orderBy = fmt.Sprintf("citation_count %s, runtime_total DESC, id ASC", sortDir)
	case "author_reputation":
		orderBy = fmt.Sprintf("max_author_hindex %s, runtime_total DESC, id ASC", sortDir)
	default: // "relevancy" or empty
		orderBy = fmt.Sprintf("runtime_total %s, published_date DESC NULLS LAST, id ASC", sortDir)
	}

	rows, err := s.db.QueryContext(ctx, `
WITH filtered AS (
    SELECT `+rankedPaperColumns+`,
        CASE
			WHEN NOT $`+fmt.Sprintf("%d", useSemanticIdx)+` OR r.abstract_embedding IS NULL THEN 0.0
            ELSE GREATEST(0::double precision, 1 - (r.abstract_embedding <=> $`+fmt.Sprintf("%d", vectorIdx)+`::vector(384)))
        END AS runtime_keyword,
        CASE
            WHEN p.published_date IS NULL THEN 0.1
            ELSE EXP(-0.00385 * GREATEST(EXTRACT(EPOCH FROM (now() - p.published_date)) / 86400.0, 0))
        END AS runtime_recency,
        CASE
            WHEN p.published_date IS NULL THEN 0.0
            ELSE r.citation_count::double precision / GREATEST(EXTRACT(EPOCH FROM (now() - p.published_date)) / 2592000.0, 1)
        END AS raw_velocity
	`+paperJoinForUser(1)+`
    `+where+`
),
stats AS (
    SELECT COALESCE(MAX(raw_velocity), 0.0) AS max_velocity FROM filtered
),
scored AS (
    SELECT filtered.*,
        CASE
            WHEN stats.max_velocity <= 0 THEN 0.0
            ELSE LEAST(1.0, filtered.raw_velocity / stats.max_velocity)
        END AS runtime_velocity,
		filtered.score_static + ($`+fmt.Sprintf("%d", weightKeywordIdx)+` * filtered.runtime_keyword) AS runtime_static
    FROM filtered
    CROSS JOIN stats
),
ranked AS (
    SELECT scored.*,
		runtime_static + ($`+fmt.Sprintf("%d", weightRecencyIdx)+` * runtime_recency) + ($`+fmt.Sprintf("%d", weightVelocityIdx)+` * runtime_velocity) AS runtime_total
    FROM scored
),
filtered_ranked AS (
	SELECT ranked.*, COUNT(*) OVER() AS total_rows
	FROM ranked
	WHERE runtime_total >= $`+fmt.Sprintf("%d", minScoreIdx)+`
)
SELECT *
FROM filtered_ranked
ORDER BY `+orderBy+`
LIMIT $`+fmt.Sprintf("%d", limitIdx)+` OFFSET $`+fmt.Sprintf("%d", offsetIdx), args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	out := make([]featurespapers.RankedPaper, 0, params.PageSize)
	for rows.Next() {
		p, keyword, runtimeStatic, recency, velocity, total, totalRows, err := scanRankedPaper(rows)
		if err != nil {
			return nil, err
		}
		p.ScoreKeyword = keyword
		p.ScoreStatic = runtimeStatic
		out = append(out, featurespapers.RankedPaper{
			Paper:     p,
			Total:     total,
			Recency:   recency,
			Velocity:  velocity,
			TotalRows: totalRows,
		})
	}
	return out, rows.Err()
}

func (s *Store) ListBookmarkedPapers(ctx context.Context) ([]*model.Paper, error) {
	userID := userctx.UserIDFromContext(ctx)
	rows, err := s.db.QueryContext(ctx,
		`SELECT `+paperColumns+` `+paperJoinForUser(1)+` WHERE ub.paper_id IS NOT NULL`,
		userID,
	)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	return collectPapers(rows)
}

func (s *Store) SearchVenues(ctx context.Context, q string, limit int) ([]string, error) {
	if limit <= 0 || limit > 100 {
		limit = 20
	}
	rows, err := s.db.QueryContext(ctx, `
SELECT DISTINCT r.venue_normalized
FROM paper_runtime r
WHERE r.venue_normalized IS NOT NULL
  AND r.venue_normalized ILIKE $1
ORDER BY r.venue_normalized
LIMIT $2`, "%"+q+"%", limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make([]string, 0, limit)
	for rows.Next() {
		var v string
		if err := rows.Scan(&v); err != nil {
			return nil, err
		}
		out = append(out, v)
	}
	return out, rows.Err()
}

func (s *Store) ListUnenrichedPapers(ctx context.Context, limit int) ([]*model.Paper, error) {
	userID := userctx.UserIDFromContext(ctx)
	rows, err := s.db.QueryContext(ctx, `
SELECT `+paperColumns+`
`+paperJoinForUser(2)+`
WHERE r.enriched_at IS NULL
ORDER BY r.enrich_tried_at ASC NULLS FIRST
LIMIT $1`, limit, userID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	return collectPapers(rows)
}

func (s *Store) ListUnembeddedPapers(ctx context.Context, limit int) ([]*model.Paper, error) {
	userID := userctx.UserIDFromContext(ctx)
	rows, err := s.db.QueryContext(ctx, `
SELECT `+paperColumns+`
`+paperJoinForUser(2)+`
WHERE r.abstract_embedding IS NULL
ORDER BY r.embed_tried_at ASC NULLS FIRST
LIMIT $1`, limit, userID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	return collectPapers(rows)
}

func (s *Store) ListNotDonePapers(ctx context.Context, page, pageSize int, includeHidden bool) ([]*model.Paper, int, error) {
	userID := userctx.UserIDFromContext(ctx)

	if page < 1 {
		page = 1
	}
	if pageSize < 1 || pageSize > 500 {
		pageSize = 100
	}
	offset := (page - 1) * pageSize

	rows, err := s.db.QueryContext(ctx, `
SELECT `+paperColumns+`, COUNT(*) OVER() AS total_rows
`+paperJoinForUser(4)+`
WHERE r.enriched_at IS NULL
  AND ($1::boolean OR COALESCE(ups.hidden, FALSE) = false)
ORDER BY p.published_date DESC NULLS LAST, p.id ASC
LIMIT $2 OFFSET $3`, includeHidden, pageSize, offset, userID)
	if err != nil {
		return nil, 0, err
	}
	defer rows.Close()

	out := make([]*model.Paper, 0, pageSize)
	total := 0
	for rows.Next() {
		p, rowTotal, scanErr := scanPaperWithTotal(rows)
		if scanErr != nil {
			return nil, 0, scanErr
		}
		if rowTotal > total {
			total = rowTotal
		}
		out = append(out, p)
	}
	if err := rows.Err(); err != nil {
		return nil, 0, err
	}

	return out, total, nil
}
func (s *Store) GetSimilarPapers(ctx context.Context, paperID string, n int) ([]*model.Paper, error) {
	userID := userctx.UserIDFromContext(ctx)
	rows, err := s.db.QueryContext(ctx, `
SELECT `+paperColumns+`
`+paperJoinForUser(3)+`
JOIN paper_runtime target ON target.paper_id = $1
WHERE r.abstract_embedding IS NOT NULL AND target.abstract_embedding IS NOT NULL AND p.id != $1
ORDER BY r.abstract_embedding <=> target.abstract_embedding, p.id ASC
LIMIT $2
`, paperID, n, userID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	return collectPapers(rows)
}

// QueryPendingEnrich returns pending enrichment papers with source-agnostic
// lookup IDs usable by OpenAlex (ARXIV/DOI/ACL).
func (s *Store) QueryPendingEnrich(ctx context.Context, limit int) ([]PendingEnrichPaper, error) {
	rows, err := s.db.QueryContext(ctx, `
SELECT p.id, p.arxiv_id, p.doi FROM papers p
JOIN paper_runtime r ON r.paper_id = p.id
WHERE r.enriched_at IS NULL AND r.enrich_error IS NULL
ORDER BY r.enrich_tried_at ASC NULLS FIRST
LIMIT $1`, limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make([]PendingEnrichPaper, 0, limit)
	for rows.Next() {
		var id string
		var arxivID, doi *string
		if err := rows.Scan(&id, &arxivID, &doi); err != nil {
			return nil, err
		}

		if arxivID != nil && *arxivID != "" {
			clean := strings.ToLower(*arxivID)
			// Strip OAI prefix if present (for papers ingested before the fix).
			clean = strings.TrimPrefix(clean, "oai:arxiv.org:")
			// Strip version suffix so OpenAlex DOI lookup works.
			if i := strings.LastIndex(clean, "v"); i > 0 {
				candidate := clean[:i]
				if len(candidate) > 0 && candidate[len(candidate)-1] >= '0' && candidate[len(candidate)-1] <= '9' {
					clean = candidate
				}
			}
			out = append(out, PendingEnrichPaper{ID: id, LookupID: "ARXIV:" + clean})
			continue
		}

		if doi != nil && *doi != "" {
			out = append(out, PendingEnrichPaper{ID: id, LookupID: "DOI:" + *doi})
			continue
		}

		if strings.HasPrefix(id, "acl:") {
			out = append(out, PendingEnrichPaper{ID: id, LookupID: "ACL:" + id[4:]})
			continue
		}

		// No usable identifier — return with empty LookupID so the enrich stage
		// can immediately mark it as permanently failed.
		out = append(out, PendingEnrichPaper{ID: id, LookupID: ""})
	}
	return out, rows.Err()
}

// QueryFailedEnrichByPolicy returns papers in failed_enrich state that are ready
// to retry according to the provided retry policy.
func (s *Store) QueryFailedEnrichByPolicy(ctx context.Context, limit, maxRetries, retryAfterHours int) ([]PendingEnrichPaper, error) {
	if maxRetries <= 0 {
		maxRetries = 7
	}
	if retryAfterHours <= 0 {
		retryAfterHours = 24
	}

	rows, err := s.db.QueryContext(ctx, `
SELECT p.id, p.arxiv_id, p.doi FROM papers p
JOIN paper_runtime r ON r.paper_id = p.id
WHERE r.enrich_error IS NOT NULL AND r.enriched_at IS NULL
AND r.enrich_retry_count < $1
AND (r.enrich_tried_at IS NULL OR r.enrich_tried_at < now() - (($2::int || ' hours')::interval))
ORDER BY r.enrich_tried_at ASC NULLS FIRST
LIMIT $3`, maxRetries, retryAfterHours, limit)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := make([]PendingEnrichPaper, 0, limit)
	for rows.Next() {
		var id string
		var arxivID, doi *string
		if err := rows.Scan(&id, &arxivID, &doi); err != nil {
			return nil, err
		}

		if arxivID != nil && *arxivID != "" {
			clean := strings.ToLower(*arxivID)
			// Strip OAI prefix if present (for papers ingested before the fix).
			clean = strings.TrimPrefix(clean, "oai:arxiv.org:")
			// Strip version suffix so OpenAlex DOI lookup works.
			if i := strings.LastIndex(clean, "v"); i > 0 {
				candidate := clean[:i]
				if len(candidate) > 0 && candidate[len(candidate)-1] >= '0' && candidate[len(candidate)-1] <= '9' {
					clean = candidate
				}
			}
			out = append(out, PendingEnrichPaper{ID: id, LookupID: "ARXIV:" + clean})
			continue
		}

		if doi != nil && *doi != "" {
			out = append(out, PendingEnrichPaper{ID: id, LookupID: "DOI:" + *doi})
			continue
		}

		if strings.HasPrefix(id, "acl:") {
			out = append(out, PendingEnrichPaper{ID: id, LookupID: "ACL:" + id[4:]})
			continue
		}

		// No usable identifier — return with empty LookupID so the enrich stage
		// can immediately mark it as permanently failed.
		out = append(out, PendingEnrichPaper{ID: id, LookupID: ""})
	}
	return out, rows.Err()
}

func (s *Store) QueryPendingEmbed(ctx context.Context, limit int, exclude []string) ([]*model.Paper, error) {
	userID := userctx.UserIDFromContext(ctx)

	if len(exclude) == 0 {
		rows, err := s.db.QueryContext(ctx, `
SELECT `+paperColumns+`
`+paperJoinForUser(2)+` WHERE r.abstract_embedding IS NULL AND r.embed_error IS NULL
LIMIT $1`, limit, userID)
		if err != nil {
			return nil, err
		}
		defer rows.Close()
		return collectPapers(rows)
	}

	rows, err := s.db.QueryContext(ctx, `
SELECT `+paperColumns+`
`+paperJoinForUser(3)+`
	WHERE r.abstract_embedding IS NULL AND r.embed_error IS NULL AND p.id != ALL($1)
LIMIT $2`, pq.Array(exclude), limit, userID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	return collectPapers(rows)
}

func (s *Store) QueryStaleArxiv(
	ctx context.Context, now time.Time,
	refreshNew, refreshMid, refreshOld, limit int,
) ([]string, error) {
	sixMonths := now.AddDate(0, -6, 0)
	twoYears := now.AddDate(-2, 0, 0)

	rows, err := s.db.QueryContext(ctx, `
SELECT p.arxiv_id FROM papers p
JOIN paper_runtime r ON r.paper_id = p.id
WHERE p.arxiv_id IS NOT NULL
	AND r.enriched_at IS NOT NULL
  AND (
		(p.published_date >= $1 AND r.enriched_at < now() - ($3 || ' days')::interval)
    OR
		(p.published_date >= $2 AND p.published_date < $1 AND r.enriched_at < now() - ($4 || ' days')::interval)
    OR
		(p.published_date < $2 AND r.enriched_at < now() - ($5 || ' days')::interval)
  )
LIMIT $6`,
		sixMonths, twoYears,
		fmt.Sprintf("%d", refreshNew),
		fmt.Sprintf("%d", refreshMid),
		fmt.Sprintf("%d", refreshOld),
		limit,
	)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var ids []string
	for rows.Next() {
		var id string
		if err := rows.Scan(&id); err != nil {
			return nil, err
		}
		if idx := strings.Index(id, "v"); idx > 0 {
			id = id[:idx]
		}
		ids = append(ids, id)
	}
	return ids, rows.Err()
}

func (s *Store) GetLastEnrichAt(ctx context.Context) (*time.Time, error) {
	var t *time.Time
	err := s.db.QueryRowContext(ctx, `SELECT MAX(enriched_at) FROM paper_runtime`).Scan(&t)
	return t, err
}

func (s *Store) GetPaperCounts(ctx context.Context) (PaperCounts, error) {
	userID := userctx.UserIDFromContext(ctx)

	var c PaperCounts
	err := s.db.QueryRowContext(ctx, `
SELECT
COUNT(*),
COUNT(*) FILTER (WHERE r.is_peer_reviewed),
COUNT(*) FILTER (WHERE ub.paper_id IS NOT NULL),
COUNT(*) FILTER (WHERE us.paper_id IS NOT NULL),
COUNT(*) FILTER (WHERE COALESCE(ups.hidden, FALSE)),
COUNT(*) FILTER (WHERE r.enriched_at IS NOT NULL),
COUNT(*) FILTER (WHERE r.abstract_embedding IS NOT NULL)
FROM papers p
JOIN paper_runtime r ON r.paper_id = p.id
LEFT JOIN user_paper_bookmarks ub ON ub.paper_id = p.id AND ub.user_id = $1
LEFT JOIN user_paper_stars us ON us.paper_id = p.id AND us.user_id = $1
LEFT JOIN user_paper_state ups ON ups.paper_id = p.id AND ups.user_id = $1`,
		userID,
	).Scan(
		&c.Total, &c.PeerReviewed, &c.Bookmarked,
		&c.Starred, &c.Hidden, &c.Enriched, &c.Embedded,
	)
	return c, err
}

func (s *Store) GetPipelineStateCounts(ctx context.Context) (map[string]int, error) {
	rows, err := s.db.QueryContext(ctx, `
SELECT
  CASE
    WHEN enriched_at IS NOT NULL AND abstract_embedding IS NOT NULL THEN 'done'
    WHEN enriched_at IS NOT NULL AND abstract_embedding IS NULL AND embed_error IS NULL THEN 'pending_embed'
    WHEN enriched_at IS NOT NULL AND embed_error IS NOT NULL THEN 'failed_embed'
    WHEN enriched_at IS NULL AND enrich_error IS NOT NULL THEN 'failed_enrich'
    ELSE 'pending_enrich'
  END AS pipeline_state,
  COUNT(*)
FROM paper_runtime
GROUP BY 1`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	out := map[string]int{}
	for rows.Next() {
		var state string
		var count int
		if err := rows.Scan(&state, &count); err != nil {
			return nil, err
		}
		out[state] = count
	}
	return out, rows.Err()
}

// ── Write queries ─────────────────────────────────────────────────────────────

func (s *Store) InsertPapers(ctx context.Context, papers []*model.PaperData) (int, error) {
	if len(papers) == 0 {
		return 0, nil
	}

	const colsPerRow = 10
	insertedIDs := make([]string, 0, len(papers))
	paperBatchSize := maxRowsPerInsert(colsPerRow)

	for start := 0; start < len(papers); start += paperBatchSize {
		end := start + paperBatchSize
		if end > len(papers) {
			end = len(papers)
		}

		batch := papers[start:end]
		args := make([]any, 0, len(batch)*colsPerRow)
		values := make([]string, 0, len(batch))
		argIdx := 1

		for _, p := range batch {
			values = append(values, fmt.Sprintf(
				"($%d,$%d,$%d,$%d,$%d,$%d,$%d,$%d,$%d,$%d)",
				argIdx, argIdx+1, argIdx+2, argIdx+3, argIdx+4, argIdx+5, argIdx+6, argIdx+7,
				argIdx+8, argIdx+9,
			))
			args = append(args,
				p.ID, p.ArxivID, p.DOI, p.Title, p.Abstract, p.Authors,
				p.PublishedDate, p.DatePrecision,
				p.Categories, p.URL,
			)
			argIdx += colsPerRow
		}

		query := `
INSERT INTO papers (
id, arxiv_id, doi, title, abstract, authors,
published_date, date_precision,
	categories, url
) VALUES ` + strings.Join(values, ",") + `
ON CONFLICT (id) DO NOTHING
RETURNING id`

		rows, err := s.db.QueryContext(ctx, query, args...)
		if err != nil {
			return len(insertedIDs), err
		}

		for rows.Next() {
			var id string
			if err := rows.Scan(&id); err != nil {
				rows.Close()
				return len(insertedIDs), err
			}
			insertedIDs = append(insertedIDs, id)
		}
		if err := rows.Err(); err != nil {
			rows.Close()
			return len(insertedIDs), err
		}
		if err := rows.Close(); err != nil {
			return len(insertedIDs), err
		}
	}

	if len(insertedIDs) == 0 {
		return 0, nil
	}

	idSet := make(map[string]bool, len(insertedIDs))
	for _, id := range insertedIDs {
		idSet[id] = true
	}

	insertedPapers := make([]*model.PaperData, 0, len(insertedIDs))
	for _, p := range papers {
		if !idSet[p.ID] {
			continue
		}
		insertedPapers = append(insertedPapers, p)
	}

	const runtimeColsPerRow = 7
	runtimeBatchSize := maxRowsPerInsert(runtimeColsPerRow)

	for start := 0; start < len(insertedPapers); start += runtimeBatchSize {
		end := start + runtimeBatchSize
		if end > len(insertedPapers) {
			end = len(insertedPapers)
		}

		batch := insertedPapers[start:end]
		runtimeArgs := make([]any, 0, len(batch)*runtimeColsPerRow)
		runtimeValues := make([]string, 0, len(batch))
		runtimeArgIdx := 1
		for _, p := range batch {
			runtimeValues = append(runtimeValues, fmt.Sprintf(
				"($%d,$%d,$%d,$%d,$%d,$%d,$%d)",
				runtimeArgIdx, runtimeArgIdx+1, runtimeArgIdx+2, runtimeArgIdx+3,
				runtimeArgIdx+4, runtimeArgIdx+5, runtimeArgIdx+6,
			))
			runtimeArgs = append(runtimeArgs,
				p.ID,
				p.Venue,
				p.VenueNormalized,
				p.VenueTier,
				p.CitationCount,
				p.InfluentialCitationCount,
				p.IsPeerReviewed,
			)
			runtimeArgIdx += runtimeColsPerRow
		}

		runtimeQuery := `
INSERT INTO paper_runtime (
	paper_id, venue, venue_normalized, venue_tier,
	citation_count, influential_citation_count, is_peer_reviewed
) VALUES ` + strings.Join(runtimeValues, ",") + `
ON CONFLICT (paper_id) DO NOTHING`

		if _, err := s.db.ExecContext(ctx, runtimeQuery, runtimeArgs...); err != nil {
			return len(insertedIDs), err
		}
	}

	return len(insertedIDs), nil
}

func (s *Store) InsertPaper(ctx context.Context, p *model.PaperData) error {
	_, err := s.InsertPapers(ctx, []*model.PaperData{p})
	return err
}

func (s *Store) GetExistingIDs(ctx context.Context, ids []string) (map[string]bool, error) {
	rows, err := s.db.QueryContext(ctx,
		`SELECT id FROM papers WHERE id = ANY($1)`, pq.Array(ids))
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := map[string]bool{}
	for rows.Next() {
		var id string
		if err := rows.Scan(&id); err != nil {
			return nil, err
		}
		out[id] = true
	}
	return out, rows.Err()
}

func (s *Store) ApplyEnrichments(ctx context.Context, updates []EnrichmentUpdate, now time.Time) error {
	if len(updates) == 0 {
		return nil
	}

	withVenue := make([]EnrichmentUpdate, 0, len(updates))
	withoutVenue := make([]EnrichmentUpdate, 0, len(updates))
	for _, u := range updates {
		if u.Result == nil {
			continue
		}
		if u.Result.Venue != nil {
			withVenue = append(withVenue, u)
		} else {
			withoutVenue = append(withoutVenue, u)
		}
	}

	if len(withVenue) > 0 {
		const rowArgs = 8
		args := make([]any, 0, len(withVenue)*rowArgs+1)
		values := make([]string, 0, len(withVenue))
		argIdx := 1
		for _, u := range withVenue {
			r := u.Result
			values = append(values, fmt.Sprintf(
				"($%d::text,CAST($%d AS integer),CAST($%d AS integer),CAST($%d AS integer),$%d,$%d,CAST($%d AS double precision),$%d::boolean)",
				argIdx, argIdx+1, argIdx+2, argIdx+3, argIdx+4, argIdx+5, argIdx+6, argIdx+7,
			))
			args = append(args,
				u.PaperID,
				r.CitationCount,
				r.InfluentialCitationCount,
				r.MaxAuthorHindex,
				r.Venue,
				r.VenueNormalized,
				r.VenueTier,
				r.IsPeerReviewed,
			)
			argIdx += rowArgs
		}
		nowIdx := argIdx
		args = append(args, now)

		query := `
UPDATE paper_runtime AS r
SET
	citation_count = v.citation_count,
	influential_citation_count = v.influential_citation_count,
	max_author_hindex = v.max_author_hindex,
	venue = v.venue,
	venue_normalized = v.venue_normalized,
	venue_tier = GREATEST(COALESCE(r.venue_tier,0.0), v.venue_tier),
	is_peer_reviewed = v.is_peer_reviewed,
	enriched_at = $` + fmt.Sprintf("%d", nowIdx) + `,
	enrich_tried_at = $` + fmt.Sprintf("%d", nowIdx) + `,
	enrich_error = NULL
FROM (VALUES ` + strings.Join(values, ",") + `)
	AS v(id, citation_count, influential_citation_count, max_author_hindex, venue, venue_normalized, venue_tier, is_peer_reviewed)
WHERE r.paper_id = v.id`

		if _, err := s.db.ExecContext(ctx, query, args...); err != nil {
			return err
		}
	}

	if len(withoutVenue) > 0 {
		const rowArgs = 4
		args := make([]any, 0, len(withoutVenue)*rowArgs+1)
		values := make([]string, 0, len(withoutVenue))
		argIdx := 1
		for _, u := range withoutVenue {
			r := u.Result
			values = append(values, fmt.Sprintf("($%d::text,CAST($%d AS integer),CAST($%d AS integer),CAST($%d AS integer))", argIdx, argIdx+1, argIdx+2, argIdx+3))
			args = append(args,
				u.PaperID,
				r.CitationCount,
				r.InfluentialCitationCount,
				r.MaxAuthorHindex,
			)
			argIdx += rowArgs
		}
		nowIdx := argIdx
		args = append(args, now)

		query := `
UPDATE paper_runtime AS r
SET
	citation_count = v.citation_count,
	influential_citation_count = v.influential_citation_count,
	max_author_hindex = v.max_author_hindex,
	enriched_at = $` + fmt.Sprintf("%d", nowIdx) + `,
	enrich_tried_at = $` + fmt.Sprintf("%d", nowIdx) + `,
	enrich_error = NULL
FROM (VALUES ` + strings.Join(values, ",") + `)
	AS v(id, citation_count, influential_citation_count, max_author_hindex)
WHERE r.paper_id = v.id`

		if _, err := s.db.ExecContext(ctx, query, args...); err != nil {
			return err
		}
	}

	return nil
}

func (s *Store) MarkEnrichFailed(ctx context.Context, paperID, reason string, now time.Time) error {
	_, err := s.db.ExecContext(ctx, `
UPDATE paper_runtime SET
enrich_tried_at = $2, enrich_error = $3,
enrich_retry_count = enrich_retry_count + 1
WHERE paper_id = $1`, paperID, now, reason)
	return err
}

// MarkEnrichNoRetry marks a paper as permanently failed with a very high retry
// count so it is never picked up by QueryFailedEnrichByPolicy again.
func (s *Store) MarkEnrichNoRetry(ctx context.Context, paperID, reason string, now time.Time) error {
	_, err := s.db.ExecContext(ctx, `
UPDATE paper_runtime SET
enrich_tried_at = $2, enrich_error = $3,
enrich_retry_count = 9999
WHERE paper_id = $1`, paperID, now, reason)
	return err
}

func (s *Store) ApplyEmbedding(ctx context.Context, paperID string, blob []byte, now time.Time) error {
	vector := application.VectorLiteral(application.Float32sFromBytes(blob))
	_, err := s.db.ExecContext(ctx, `
UPDATE paper_runtime SET
abstract_embedding = $2::text::vector(384),
embed_tried_at = $3, embed_error = NULL
WHERE paper_id = $1`, paperID, vector, now)
	return err
}

func (s *Store) MarkEmbedFailed(ctx context.Context, paperID, reason string, now time.Time) error {
	_, err := s.db.ExecContext(ctx, `
UPDATE paper_runtime SET embed_tried_at = $2, embed_error = $3
WHERE paper_id = $1`, paperID, now, reason)
	return err
}

func (s *Store) UpdateStableScoresBatch(ctx context.Context, updates []model.StableScoreUpdate) error {
	for start := 0; start < len(updates); start += stableScoreUpdateBatchSize {
		end := start + stableScoreUpdateBatchSize
		if end > len(updates) {
			end = len(updates)
		}
		if err := s.updateStableScoresChunk(ctx, updates[start:end]); err != nil {
			return err
		}
	}
	return nil
}

func (s *Store) ApplyEnrichmentForStale(ctx context.Context, paperID string, r *model.EnrichmentResult, now time.Time) error {
	if r.Venue != nil {
		_, err := s.db.ExecContext(ctx, `
UPDATE paper_runtime SET
citation_count = $2, influential_citation_count = $3,
max_author_hindex = $4,
venue = $5, venue_normalized = $6, venue_tier = GREATEST(COALESCE(venue_tier,0), $7),
is_peer_reviewed = $8,
enriched_at = $9, enrich_tried_at = $9, enrich_error = NULL
WHERE paper_id = $1`,
			paperID, r.CitationCount, r.InfluentialCitationCount,
			r.MaxAuthorHindex, r.Venue, r.VenueNormalized, r.VenueTier, r.IsPeerReviewed, now,
		)
		return err
	}
	_, err := s.db.ExecContext(ctx, `
UPDATE paper_runtime SET
citation_count = $2, influential_citation_count = $3,
max_author_hindex = $4,
enriched_at = $5, enrich_tried_at = $5, enrich_error = NULL
WHERE paper_id = $1`,
		paperID, r.CitationCount, r.InfluentialCitationCount, r.MaxAuthorHindex, now,
	)
	return err
}

func (s *Store) GetPaperByArxivID(ctx context.Context, baseID string) (*model.Paper, error) {
	userID := userctx.UserIDFromContext(ctx)
	return scanPaper(s.db.QueryRowContext(ctx,
		`SELECT `+paperColumns+` `+paperJoinForUser(2)+` WHERE p.arxiv_id LIKE $1 || '%' LIMIT 1`,
		baseID, userID,
	))
}

// ── Toggle actions ────────────────────────────────────────────────────────────

func (s *Store) ToggleBookmark(ctx context.Context, id string) (*model.Paper, error) {
	userID := userctx.UserIDFromContext(ctx)
	_, err := s.db.ExecContext(ctx, `
WITH deleted AS (
	DELETE FROM user_paper_bookmarks
	WHERE user_id = $1 AND paper_id = $2
	RETURNING paper_id
)
INSERT INTO user_paper_bookmarks (user_id, paper_id)
SELECT $1, $2
WHERE NOT EXISTS (SELECT 1 FROM deleted)`, userID, id)
	if err != nil {
		return nil, err
	}
	return s.GetPaper(ctx, id)
}

func (s *Store) ToggleStar(ctx context.Context, id string) (*model.Paper, error) {
	userID := userctx.UserIDFromContext(ctx)
	_, err := s.db.ExecContext(ctx, `
WITH deleted AS (
	DELETE FROM user_paper_stars
	WHERE user_id = $1 AND paper_id = $2
	RETURNING paper_id
)
INSERT INTO user_paper_stars (user_id, paper_id)
SELECT $1, $2
WHERE NOT EXISTS (SELECT 1 FROM deleted)`, userID, id)
	if err != nil {
		return nil, err
	}
	return s.GetPaper(ctx, id)
}

func (s *Store) ToggleHide(ctx context.Context, id string) (*model.Paper, error) {
	userID := userctx.UserIDFromContext(ctx)
	_, err := s.db.ExecContext(ctx, `
INSERT INTO user_paper_state (user_id, paper_id, hidden)
VALUES ($1, $2, TRUE)
ON CONFLICT (user_id, paper_id) DO UPDATE
  SET hidden = NOT user_paper_state.hidden`, userID, id)
	if err != nil {
		return nil, err
	}
	return s.GetPaper(ctx, id)
}

func (s *Store) MarkRead(ctx context.Context, id string) (*model.Paper, error) {
	userID := userctx.UserIDFromContext(ctx)
	_, err := s.db.ExecContext(ctx, `
INSERT INTO user_paper_state (user_id, paper_id, read_at)
VALUES ($1, $2, now())
ON CONFLICT (user_id, paper_id) DO UPDATE
  SET read_at = CASE WHEN user_paper_state.read_at IS NULL THEN now() ELSE NULL END`, userID, id)
	if err != nil {
		return nil, err
	}
	return s.GetPaper(ctx, id)
}

// ── Internal helpers ──────────────────────────────────────────────────────────

func collectPapers(rows *sql.Rows) ([]*model.Paper, error) {
	var out []*model.Paper
	for rows.Next() {
		p, err := scanPaper(rows)
		if err != nil {
			return nil, err
		}
		out = append(out, p)
	}
	return out, rows.Err()
}

func (s *Store) updateStableScoresChunk(ctx context.Context, updates []model.StableScoreUpdate) error {
	if len(updates) == 0 {
		return nil
	}

	const rowArgs = 5
	args := make([]any, 0, len(updates)*rowArgs)
	values := make([]string, 0, len(updates))
	argIdx := 1
	for _, update := range updates {
		values = append(values, fmt.Sprintf(
			"($%d::text, CAST($%d AS real), CAST($%d AS real), CAST($%d AS real), CAST($%d AS real))",
			argIdx, argIdx+1, argIdx+2, argIdx+3, argIdx+4,
		))
		args = append(args,
			update.PaperID,
			update.ScoreCitations,
			update.ScoreVenue,
			update.ScoreAuthor,
			update.ScoreStatic,
		)
		argIdx += rowArgs
	}

	_, err := s.db.ExecContext(ctx, `
UPDATE paper_runtime AS r
SET
	score_citations = v.score_citations,
	score_venue = v.score_venue,
	score_author = v.score_author,
	score_static = v.score_static
FROM (VALUES `+strings.Join(values, ",")+`)
	AS v(paper_id, score_citations, score_venue, score_author, score_static)
WHERE r.paper_id = v.paper_id`, args...)
	return err
}

func scanRankedPaper(row rowScanner) (*model.Paper, float64, float64, float64, float64, float64, int, error) {
	var p model.Paper
	var keyword, recency, rawVelocity, velocity, runtimeStatic, total float64
	var totalRows int
	targets := append(rankedPaperScanTargets(&p), &keyword, &recency, &rawVelocity, &velocity, &runtimeStatic, &total, &totalRows)
	if err := row.Scan(targets...); err != nil {
		return nil, 0, 0, 0, 0, 0, 0, fmt.Errorf("scanRankedPaper: %w", err)
	}
	return &p, keyword, runtimeStatic, recency, velocity, total, totalRows, nil
}

func scanPaperWithTotal(row rowScanner) (*model.Paper, int, error) {
	var p model.Paper
	var embeddingText sql.NullString
	var totalRows int
	targets := append(paperScanTargets(&p, &embeddingText), &totalRows)
	if err := row.Scan(targets...); err != nil {
		return nil, 0, fmt.Errorf("scanPaperWithTotal: %w", err)
	}
	if embeddingText.Valid {
		embedding, err := application.Float32sFromVectorText(embeddingText.String)
		if err != nil {
			return nil, 0, fmt.Errorf("scanPaperWithTotal embedding: %w", err)
		}
		p.AbstractEmbedding = embedding
	}
	return &p, totalRows, nil
}
