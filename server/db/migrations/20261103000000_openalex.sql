-- migrate:up
-- Every paper is looked up in both Semantic Scholar and OpenAlex, and each source keeps its
-- own columns. citation_count, author_h_indexes, author_reputation and venue_key are derived
-- from both by the application whenever one of them changes.
ALTER TABLE papers ADD COLUMN doi TEXT;
CREATE INDEX papers_doi_idx ON papers (doi);
ALTER TABLE papers ADD COLUMN oa_work_id TEXT;
CREATE INDEX papers_oa_work_id_idx ON papers (oa_work_id);
ALTER TABLE papers ADD COLUMN oa_looked_up_at TIMESTAMPTZ;
ALTER TABLE papers ADD COLUMN oa_citation_count INTEGER;
ALTER TABLE papers ADD COLUMN oa_venue TEXT;
ALTER TABLE papers ADD COLUMN oa_author_h_indexes INTEGER[];

ALTER TABLE papers RENAME COLUMN citation_count TO s2_citation_count;
ALTER TABLE papers ADD COLUMN citation_count INTEGER;
UPDATE papers SET citation_count = s2_citation_count;

ALTER TABLE papers RENAME COLUMN author_h_indexes TO s2_author_h_indexes;
ALTER TABLE papers ADD COLUMN author_h_indexes INTEGER[];
UPDATE papers SET author_h_indexes = s2_author_h_indexes;

-- The venue key turns from a generated column into one the application writes.
ALTER TABLE papers ADD COLUMN derived_venue_key TEXT;
UPDATE papers SET derived_venue_key = venue_key;
DROP INDEX papers_venue_key_idx;
ALTER TABLE papers DROP COLUMN venue_key;
DROP FUNCTION paper_venue_key(TEXT, TEXT);
ALTER TABLE papers RENAME COLUMN derived_venue_key TO venue_key;
CREATE INDEX papers_venue_key_idx ON papers (venue_key);

-- migrate:down
ALTER TABLE papers DROP COLUMN author_h_indexes;
ALTER TABLE papers RENAME COLUMN s2_author_h_indexes TO author_h_indexes;
ALTER TABLE papers DROP COLUMN citation_count;
ALTER TABLE papers RENAME COLUMN s2_citation_count TO citation_count;
ALTER TABLE papers DROP COLUMN oa_author_h_indexes;
ALTER TABLE papers DROP COLUMN oa_venue;
ALTER TABLE papers DROP COLUMN oa_citation_count;
ALTER TABLE papers DROP COLUMN oa_looked_up_at;
ALTER TABLE papers DROP COLUMN oa_work_id;
ALTER TABLE papers DROP COLUMN doi;
-- The venue key stays a plain column; down migrations don't restore its SQL function.
