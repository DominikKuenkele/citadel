-- migrate:up transaction:false
-- Dropping the vectors frees their space only once the table is rewritten.
vacuum full papers;

-- migrate:down
