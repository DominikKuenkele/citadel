-- migrate:up
-- Papers can come from the ACL Anthology or a venue search without being on arXiv.
ALTER TABLE papers ALTER COLUMN arxiv_id DROP NOT NULL;
ALTER TABLE papers ADD COLUMN acl_id TEXT UNIQUE;
ALTER TABLE papers ADD CONSTRAINT papers_identity_check
    CHECK (arxiv_id IS NOT NULL OR acl_id IS NOT NULL OR s2_corpus_id IS NOT NULL);

-- migrate:down
ALTER TABLE papers DROP CONSTRAINT papers_identity_check;
ALTER TABLE papers DROP COLUMN acl_id;
ALTER TABLE papers ALTER COLUMN arxiv_id SET NOT NULL;
