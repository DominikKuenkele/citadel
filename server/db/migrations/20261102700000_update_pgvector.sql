-- migrate:up
-- A newer pgvector image only brings the extension's files; existing databases keep the
-- old version of its SQL objects until updated.
ALTER EXTENSION vector UPDATE;

-- migrate:down
