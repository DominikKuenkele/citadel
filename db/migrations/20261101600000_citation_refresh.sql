-- migrate:up
ALTER TABLE papers ADD COLUMN refreshed_at TIMESTAMPTZ;

-- migrate:down
ALTER TABLE papers DROP COLUMN refreshed_at;
