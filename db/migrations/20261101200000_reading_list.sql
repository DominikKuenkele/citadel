-- migrate:up
CREATE TABLE reading_list (
    paper_id BIGINT PRIMARY KEY REFERENCES papers (id) ON DELETE CASCADE,
    added_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- "Saved" used to mean both "more like this" and "read later".
INSERT INTO reading_list (paper_id, added_at)
SELECT paper_id, min(created_at) FROM paper_actions WHERE action = 'saved' GROUP BY paper_id;

ALTER TABLE paper_actions DROP CONSTRAINT paper_actions_action_check;
UPDATE paper_actions SET action = CASE action WHEN 'saved' THEN 'more' ELSE 'less' END;
ALTER TABLE paper_actions ADD CONSTRAINT paper_actions_action_check
    CHECK (action IN ('more', 'less', 'read_later'));

-- migrate:down
ALTER TABLE paper_actions DROP CONSTRAINT paper_actions_action_check;
UPDATE paper_actions SET action = CASE action WHEN 'more' THEN 'saved' ELSE 'dismissed' END;
DELETE FROM paper_actions WHERE action NOT IN ('saved', 'dismissed');
ALTER TABLE paper_actions ADD CONSTRAINT paper_actions_action_check
    CHECK (action IN ('saved', 'dismissed'));
DROP TABLE reading_list;
