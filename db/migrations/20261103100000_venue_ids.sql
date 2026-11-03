-- migrate:up
-- OpenAlex's stable id of a paper's venue: its names vary across years and editions,
-- unlike Semantic Scholar's normalised venue names.
ALTER TABLE papers ADD COLUMN oa_source_id TEXT;
CREATE INDEX papers_oa_source_id_idx ON papers (oa_source_id);

-- Which venue a source's venue stands for (Semantic Scholar's by name, OpenAlex's by source
-- id): an Anthology venue code, or for venues outside the Anthology Semantic Scholar's name.
-- Most are learned from papers that carry both; manual ones are set in Settings and win.
CREATE TABLE venue_aliases (
    source     TEXT NOT NULL CHECK (source IN ('s2', 'openalex')),
    source_id  TEXT NOT NULL,
    venue      TEXT NOT NULL,
    papers     INTEGER NOT NULL,
    share      DOUBLE PRECISION NOT NULL,
    manual     BOOLEAN NOT NULL DEFAULT false,
    learned_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (source, source_id)
);

-- migrate:down
DROP TABLE venue_aliases;
ALTER TABLE papers DROP COLUMN oa_source_id;
