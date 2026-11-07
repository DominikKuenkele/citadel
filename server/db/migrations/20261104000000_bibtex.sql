-- migrate:up
-- The Anthology's own BibTeX entry of a paper, without its abstract, for citing it.
ALTER TABLE papers ADD COLUMN acl_bibtex TEXT;
-- The next harvest imports the dump again, which fills it for the papers already stored.
UPDATE source_states SET etag = NULL WHERE source = 'anthology';

-- A paper's key for \cite, fixed once given out. Checked at commit, so merging duplicates
-- can move a key from the removed copy to the kept one.
ALTER TABLE library_entries ADD COLUMN citation_key TEXT;
ALTER TABLE library_entries ADD CONSTRAINT library_entries_citation_key_key
    UNIQUE (user_id, citation_key) DEFERRABLE INITIALLY DEFERRED;

-- migrate:down
ALTER TABLE library_entries DROP COLUMN citation_key;
ALTER TABLE papers DROP COLUMN acl_bibtex;
