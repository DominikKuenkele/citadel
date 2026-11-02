-- migrate:up
-- The abstract already summarises a paper well enough, so the TL;DR isn't fetched any more.
ALTER TABLE papers DROP COLUMN tldr;

-- migrate:down
ALTER TABLE papers ADD COLUMN tldr TEXT;
