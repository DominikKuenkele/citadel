-- migrate:up
-- A user's library: the reading list and the starred papers become marks of one entry per
-- paper. An entry only exists while it holds something.
CREATE TABLE library_entries (
    user_id    BIGINT NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    paper_id   BIGINT NOT NULL REFERENCES papers (id) ON DELETE CASCADE,
    status     TEXT CHECK (status IN ('to-read', 'read')),
    starred    BOOLEAN NOT NULL DEFAULT false,
    note       TEXT,
    added_at   TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, paper_id)
);

INSERT INTO library_entries (user_id, paper_id, status, starred, added_at)
SELECT coalesce(r.user_id, s.user_id), coalesce(r.paper_id, s.paper_id),
       CASE WHEN r.paper_id IS NOT NULL THEN 'to-read' END, s.paper_id IS NOT NULL,
       least(r.added_at, s.starred_at)
FROM reading_list r FULL JOIN stars s ON s.user_id = r.user_id AND s.paper_id = r.paper_id;

DROP TABLE reading_list;
DROP TABLE stars;

-- migrate:down
CREATE TABLE reading_list (
    user_id  BIGINT NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    paper_id BIGINT NOT NULL REFERENCES papers (id) ON DELETE CASCADE,
    added_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, paper_id)
);
CREATE TABLE stars (
    user_id    BIGINT NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    paper_id   BIGINT NOT NULL REFERENCES papers (id) ON DELETE CASCADE,
    starred_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, paper_id)
);
INSERT INTO reading_list (user_id, paper_id, added_at)
SELECT user_id, paper_id, added_at FROM library_entries WHERE status = 'to-read';
INSERT INTO stars (user_id, paper_id, starred_at)
SELECT user_id, paper_id, added_at FROM library_entries WHERE starred;
DROP TABLE library_entries;
