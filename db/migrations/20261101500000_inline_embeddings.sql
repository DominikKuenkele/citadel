-- migrate:up
-- Every list compares all embeddings with a topic's seeds. Stored out of line (TOAST),
-- each 3 KB vector was fetched and reassembled once per paper and seed, which made
-- that comparison about ten times slower; a row still fits a page with it inline.
ALTER TABLE papers ALTER COLUMN embedding SET STORAGE PLAIN;
UPDATE papers SET embedding = embedding::real[]::vector WHERE embedding IS NOT NULL;

-- migrate:down
ALTER TABLE papers ALTER COLUMN embedding SET STORAGE EXTERNAL;
