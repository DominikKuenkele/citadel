-- migrate:up
-- Neither was ever read: the action log outlived the saved/dismissed design it was
-- written for, and topics never got a description.
DROP TABLE paper_actions;
ALTER TABLE topics DROP COLUMN description;

-- migrate:down
ALTER TABLE topics ADD COLUMN description TEXT NOT NULL DEFAULT '';
CREATE TABLE paper_actions (
    id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id    BIGINT NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    paper_id   BIGINT NOT NULL REFERENCES papers (id) ON DELETE CASCADE,
    topic_id   BIGINT REFERENCES topics (id) ON DELETE SET NULL,
    action     TEXT NOT NULL CHECK (action IN ('more', 'less', 'read_later', 'star')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
