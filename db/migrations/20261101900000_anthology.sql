-- migrate:up
ALTER TABLE papers ADD COLUMN date_precision TEXT NOT NULL DEFAULT 'day'
    CHECK (date_precision IN ('day', 'month', 'year'));

-- Remembers what a source last delivered (e.g. the Anthology dump's ETag) and when it
-- was checked, so periodic checks can skip unchanged sources.
CREATE TABLE source_states (
    source     TEXT PRIMARY KEY,
    etag       TEXT,
    checked_at TIMESTAMPTZ NOT NULL
);

-- migrate:down
DROP TABLE source_states;
ALTER TABLE papers DROP COLUMN date_precision;
