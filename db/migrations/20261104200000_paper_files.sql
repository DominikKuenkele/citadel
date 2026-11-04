-- migrate:up
-- A user's files for a paper, stored by the SHA-256 of their content (see Citadel.Files), so
-- files never change and are shared between users. Every change takes the next revision,
-- and a removed file stays as a deleted row, so devices that sync later can tell what
-- changed since they last asked. For now each paper has its PDF; later kinds hold a tablet's
-- annotations and the copy rendered with them.
CREATE SEQUENCE paper_file_revisions;
CREATE TABLE paper_files (
    user_id    BIGINT NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    paper_id   BIGINT NOT NULL REFERENCES papers (id) ON DELETE CASCADE,
    kind       TEXT NOT NULL CHECK (kind IN ('pdf')),
    sha256     TEXT NOT NULL,
    size       BIGINT NOT NULL,
    source     TEXT NOT NULL CHECK (source IN ('anthology', 'arxiv', 'upload')),
    -- e.g. the arXiv version, or the name the uploaded file had
    detail     TEXT,
    added_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
    revision   BIGINT NOT NULL DEFAULT nextval('paper_file_revisions'),
    deleted    BOOLEAN NOT NULL DEFAULT false,
    PRIMARY KEY (user_id, paper_id, kind)
);
CREATE INDEX paper_files_revision_idx ON paper_files (user_id, revision);

-- migrate:down
DROP TABLE paper_files;
DROP SEQUENCE paper_file_revisions;
