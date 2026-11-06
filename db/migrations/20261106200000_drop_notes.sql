-- migrate:up
ALTER TABLE library_entries DROP COLUMN note;

-- migrate:down
ALTER TABLE library_entries ADD COLUMN note TEXT;
