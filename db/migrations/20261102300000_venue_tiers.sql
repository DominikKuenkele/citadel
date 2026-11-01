-- migrate:up
-- The venue a paper is rated by. Anthology ids name their venue more reliably than the
-- proceedings titles do: new ids by their volume (2026.acl-long.12 and 2024.acl-short.3
-- are both acl, 2026.findings-emnlp.3 is findings), old ids by their first letter
-- (P19-1001 is acl, W19-1001 one of the workshops). Other papers use Semantic Scholar's
-- venue name.
CREATE FUNCTION paper_venue_key(acl_id TEXT, s2_venue TEXT) RETURNS TEXT
LANGUAGE SQL IMMUTABLE PARALLEL SAFE
RETURN CASE
    WHEN acl_id ~ '^\d{4}\.' THEN split_part(split_part(acl_id, '.', 2), '-', 1)
    WHEN acl_id IS NOT NULL THEN CASE left(acl_id, 1)
        WHEN 'A' THEN 'anlp' WHEN 'C' THEN 'coling' WHEN 'D' THEN 'emnlp' WHEN 'E' THEN 'eacl'
        WHEN 'F' THEN 'jeptalnrecital' WHEN 'H' THEN 'hlt' WHEN 'I' THEN 'ijcnlp' WHEN 'J' THEN 'cl'
        WHEN 'K' THEN 'conll' WHEN 'L' THEN 'lrec' WHEN 'M' THEN 'muc' WHEN 'N' THEN 'naacl'
        WHEN 'O' THEN 'rocling' WHEN 'P' THEN 'acl' WHEN 'Q' THEN 'tacl' WHEN 'R' THEN 'ranlp'
        WHEN 'S' THEN 'semeval' WHEN 'T' THEN 'tinlap' WHEN 'U' THEN 'alta' WHEN 'W' THEN 'ws'
        WHEN 'X' THEN 'tipster' WHEN 'Y' THEN 'paclic'
        ELSE lower(left(acl_id, 1))
    END
    ELSE s2_venue
END;

ALTER TABLE papers ADD COLUMN venue_key TEXT GENERATED ALWAYS AS (paper_venue_key(acl_id, s2_venue)) STORED;
CREATE INDEX papers_venue_key_idx ON papers (venue_key);

-- Venues without a tier count as workshops if they are in the Anthology, which only
-- holds peer-reviewed work, and as preprints otherwise.
CREATE TABLE venue_tiers (
    venue TEXT PRIMARY KEY,
    tier  TEXT NOT NULL CHECK (tier IN ('tier1', 'tier2', 'workshop', 'preprint'))
);
INSERT INTO venue_tiers (venue, tier) VALUES
    ('acl', 'tier1'), ('emnlp', 'tier1'), ('naacl', 'tier1'), ('tacl', 'tier1'), ('cl', 'tier1'),
    ('eacl', 'tier2'), ('aacl', 'tier2'), ('coling', 'tier2'), ('findings', 'tier2'), ('conll', 'tier2');

ALTER TABLE score_weights DROP CONSTRAINT score_weights_component_check;
ALTER TABLE score_weights ADD CONSTRAINT score_weights_component_check
    CHECK (component IN ('topic', 'recency', 'citations', 'authors', 'venue'));

-- migrate:down
DELETE FROM score_weights WHERE component = 'venue';
ALTER TABLE score_weights DROP CONSTRAINT score_weights_component_check;
ALTER TABLE score_weights ADD CONSTRAINT score_weights_component_check
    CHECK (component IN ('topic', 'recency', 'citations', 'authors'));
DROP TABLE venue_tiers;
ALTER TABLE papers DROP COLUMN venue_key;
DROP FUNCTION paper_venue_key;
