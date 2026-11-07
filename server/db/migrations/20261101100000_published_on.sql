-- migrate:up
ALTER TABLE papers DROP COLUMN announced_on;
CREATE INDEX papers_published_on_idx ON papers (published_on);

-- Different arXiv IDs can resolve to the same Semantic Scholar paper (e.g. duplicate
-- submissions); a unique constraint would fail whole enrichment batches.
ALTER TABLE papers DROP CONSTRAINT papers_s2_corpus_id_key;

-- migrate:down
ALTER TABLE papers ADD CONSTRAINT papers_s2_corpus_id_key UNIQUE (s2_corpus_id);
DROP INDEX papers_published_on_idx;
ALTER TABLE papers ADD COLUMN announced_on DATE;
CREATE INDEX papers_announced_on_idx ON papers (announced_on);
