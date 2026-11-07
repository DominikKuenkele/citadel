-- migrate:up
-- Venue papers are matched by corpus id before they are inserted, and duplicates are
-- merged by it after each enrichment batch.
CREATE INDEX papers_s2_corpus_id_idx ON papers (s2_corpus_id);

-- When Semantic Scholar was last asked about a paper that isn't enriched yet, so ones
-- it doesn't know are asked again a day later instead of in every hourly run.
ALTER TABLE papers ADD COLUMN looked_up_at TIMESTAMPTZ;

-- migrate:down
ALTER TABLE papers DROP COLUMN looked_up_at;
DROP INDEX papers_s2_corpus_id_idx;
