-- migrate:up
-- The apps can't go through the auth proxy's login, so a signed-in user gives each device a
-- token. Only its hash is stored.
CREATE TABLE app_tokens (
    id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id    BIGINT NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    name       TEXT NOT NULL,
    hash       TEXT NOT NULL UNIQUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX app_tokens_user_id_idx ON app_tokens (user_id);

-- migrate:down
DROP TABLE app_tokens;
