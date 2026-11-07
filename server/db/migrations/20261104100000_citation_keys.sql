-- migrate:up
-- Citation keys outlive the library entry they were given for, so a paper taken out of the
-- library and put back keeps its key, and old \cite commands keep working. Uniqueness is
-- checked at commit, so merging duplicates can move a key from the removed copy.
CREATE TABLE citation_keys (
    user_id  BIGINT NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    paper_id BIGINT NOT NULL REFERENCES papers (id) ON DELETE CASCADE,
    key      TEXT NOT NULL,
    PRIMARY KEY (user_id, paper_id),
    CONSTRAINT citation_keys_key_key UNIQUE (user_id, key) DEFERRABLE INITIALLY DEFERRED
);
INSERT INTO citation_keys (user_id, paper_id, key)
SELECT user_id, paper_id, citation_key FROM library_entries WHERE citation_key IS NOT NULL;
ALTER TABLE library_entries DROP COLUMN citation_key;

-- migrate:down
ALTER TABLE library_entries ADD COLUMN citation_key TEXT;
ALTER TABLE library_entries ADD CONSTRAINT library_entries_citation_key_key
    UNIQUE (user_id, citation_key) DEFERRABLE INITIALLY DEFERRED;
UPDATE library_entries e SET citation_key = k.key
FROM citation_keys k WHERE k.user_id = e.user_id AND k.paper_id = e.paper_id;
DROP TABLE citation_keys;
