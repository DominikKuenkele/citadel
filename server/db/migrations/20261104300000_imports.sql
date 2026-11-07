-- migrate:up
-- Papers known only from someone's imported BibTeX. They may have no identifier a source
-- knows them by, and only those who have them in their library see them in the paper list;
-- a harvest that brings the same paper makes it an ordinary one.
ALTER TABLE papers ADD COLUMN imported BOOLEAN NOT NULL DEFAULT false;
ALTER TABLE papers DROP CONSTRAINT papers_identity_check;
ALTER TABLE papers ADD CONSTRAINT papers_identity_check
    CHECK (arxiv_id IS NOT NULL OR acl_id IS NOT NULL OR s2_corpus_id IS NOT NULL OR doi IS NOT NULL OR imported);

-- A user's own entry for a paper, as imported; it is what they cite the paper with.
CREATE TABLE imported_entries (
    user_id     BIGINT NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    paper_id    BIGINT NOT NULL REFERENCES papers (id) ON DELETE CASCADE,
    bibtex      TEXT NOT NULL,
    imported_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, paper_id)
);

-- migrate:down
DROP TABLE imported_entries;
DELETE FROM papers WHERE imported AND arxiv_id IS NULL AND acl_id IS NULL AND s2_corpus_id IS NULL;
ALTER TABLE papers DROP CONSTRAINT papers_identity_check;
ALTER TABLE papers ADD CONSTRAINT papers_identity_check
    CHECK (arxiv_id IS NOT NULL OR acl_id IS NOT NULL OR s2_corpus_id IS NOT NULL);
ALTER TABLE papers DROP COLUMN imported;
