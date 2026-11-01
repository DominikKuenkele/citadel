-- migrate:up
-- Papers worth keeping, independent of whether they are still to be read.
CREATE TABLE stars (
    user_id    BIGINT NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    paper_id   BIGINT NOT NULL REFERENCES papers (id) ON DELETE CASCADE,
    starred_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, paper_id)
);

ALTER TABLE paper_actions DROP CONSTRAINT paper_actions_action_check;
ALTER TABLE paper_actions ADD CONSTRAINT paper_actions_action_check
    CHECK (action IN ('more', 'less', 'read_later', 'star'));

-- migrate:down
DELETE FROM paper_actions WHERE action = 'star';
ALTER TABLE paper_actions DROP CONSTRAINT paper_actions_action_check;
ALTER TABLE paper_actions ADD CONSTRAINT paper_actions_action_check
    CHECK (action IN ('more', 'less', 'read_later'));
DROP TABLE stars;
