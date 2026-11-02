-- migrate:up
-- Embeddings are computed by our own embedder, which names its model, instead of taken
-- from Semantic Scholar: its vectors would change without notice if it changed its model.
ALTER TABLE papers ADD COLUMN embedding_model TEXT;
UPDATE papers SET embedding = NULL WHERE embedding IS NOT NULL;

-- migrate:down
ALTER TABLE papers DROP COLUMN embedding_model;
