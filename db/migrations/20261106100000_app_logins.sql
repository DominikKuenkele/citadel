-- migrate:up
-- A login granted in the browser, until the app that asked for it picks up its token. The
-- challenge is the hash of a secret only that app holds.
CREATE TABLE app_logins (
    code_hash  TEXT PRIMARY KEY,
    user_id    BIGINT NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    device     TEXT NOT NULL,
    challenge  TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- migrate:down
DROP TABLE app_logins;
