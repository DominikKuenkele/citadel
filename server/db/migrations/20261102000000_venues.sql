-- migrate:up
-- Semantic Scholar's own venue name: the venue search filters by it, while `venue`
-- may hold the Anthology's longer proceedings title. Papers without an Anthology id
-- got their venue from Semantic Scholar so far.
ALTER TABLE papers ADD COLUMN s2_venue TEXT;
UPDATE papers SET s2_venue = venue WHERE acl_id IS NULL AND venue IS NOT NULL;
CREATE INDEX papers_s2_venue_idx ON papers (s2_venue);

-- Venues harvested from Semantic Scholar; being listed means being included. The venue
-- filter splits on commas, so names like "…Acoustics, Speech, and Signal Processing"
-- are searched by a comma-free alternate name (ICASSP) instead.
CREATE TABLE venues (
    name         TEXT PRIMARY KEY,
    query        TEXT NOT NULL,
    backfilled   BOOLEAN NOT NULL DEFAULT FALSE,
    harvested_at TIMESTAMPTZ,
    created_at   TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- migrate:down
DROP TABLE venues;
DROP INDEX papers_s2_venue_idx;
ALTER TABLE papers DROP COLUMN s2_venue;
