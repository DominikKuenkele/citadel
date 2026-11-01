-- migrate:up
-- Users are whoever the auth proxy lets through, identified by its stable user id.
-- Rows from before there were users belong to an owner without a subject, whom the
-- first user to sign in becomes.
CREATE TABLE users (
    id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    subject    TEXT UNIQUE,
    name       TEXT NOT NULL DEFAULT '',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
INSERT INTO users (subject) VALUES (NULL);

ALTER TABLE topics ADD COLUMN user_id BIGINT REFERENCES users (id) ON DELETE CASCADE;
UPDATE topics SET user_id = (SELECT min(id) FROM users);
ALTER TABLE topics ALTER COLUMN user_id SET NOT NULL;
ALTER TABLE topics DROP CONSTRAINT topics_name_key;
ALTER TABLE topics ADD CONSTRAINT topics_user_id_name_key UNIQUE (user_id, name);

ALTER TABLE reading_list ADD COLUMN user_id BIGINT REFERENCES users (id) ON DELETE CASCADE;
UPDATE reading_list SET user_id = (SELECT min(id) FROM users);
ALTER TABLE reading_list ALTER COLUMN user_id SET NOT NULL;
ALTER TABLE reading_list DROP CONSTRAINT reading_list_pkey;
ALTER TABLE reading_list ADD PRIMARY KEY (user_id, paper_id);

ALTER TABLE paper_actions ADD COLUMN user_id BIGINT REFERENCES users (id) ON DELETE CASCADE;
UPDATE paper_actions SET user_id = (SELECT min(id) FROM users);
ALTER TABLE paper_actions ALTER COLUMN user_id SET NOT NULL;

-- Users without saved weights rank with the defaults.
ALTER TABLE score_weights ADD COLUMN user_id BIGINT REFERENCES users (id) ON DELETE CASCADE;
UPDATE score_weights SET user_id = (SELECT min(id) FROM users);
ALTER TABLE score_weights ALTER COLUMN user_id SET NOT NULL;
ALTER TABLE score_weights DROP CONSTRAINT score_weights_pkey;
ALTER TABLE score_weights ADD PRIMARY KEY (user_id, component);

-- migrate:down
DELETE FROM score_weights WHERE user_id <> (SELECT min(id) FROM users);
ALTER TABLE score_weights DROP CONSTRAINT score_weights_pkey;
ALTER TABLE score_weights DROP COLUMN user_id;
ALTER TABLE score_weights ADD PRIMARY KEY (component);

ALTER TABLE paper_actions DROP COLUMN user_id;

DELETE FROM reading_list WHERE user_id <> (SELECT min(id) FROM users);
ALTER TABLE reading_list DROP CONSTRAINT reading_list_pkey;
ALTER TABLE reading_list DROP COLUMN user_id;
ALTER TABLE reading_list ADD PRIMARY KEY (paper_id);

DELETE FROM topics WHERE user_id <> (SELECT min(id) FROM users);
ALTER TABLE topics DROP CONSTRAINT topics_user_id_name_key;
ALTER TABLE topics DROP COLUMN user_id;
ALTER TABLE topics ADD CONSTRAINT topics_name_key UNIQUE (name);

DROP TABLE users;
