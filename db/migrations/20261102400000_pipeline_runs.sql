-- migrate:up
-- When each stage of the hourly run last completed, and how the whole run last ended.
CREATE TABLE pipeline_runs (
    stage       TEXT PRIMARY KEY,
    finished_at TIMESTAMPTZ NOT NULL,
    error       TEXT
);

-- migrate:down
DROP TABLE pipeline_runs;
