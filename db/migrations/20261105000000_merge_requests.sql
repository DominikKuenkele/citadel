-- migrate:up
-- Pairs of papers known to be one paper, merged with the next merge of duplicates; e.g. an
-- imported entry whose arXiv id and Anthology link point to two papers.
CREATE TABLE merge_requests (
    dup_id  BIGINT PRIMARY KEY REFERENCES papers (id) ON DELETE CASCADE,
    keep_id BIGINT NOT NULL REFERENCES papers (id) ON DELETE CASCADE
);

-- migrate:down
DROP TABLE merge_requests;
