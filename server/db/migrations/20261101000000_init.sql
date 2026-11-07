-- migrate:up
CREATE EXTENSION IF NOT EXISTS vector;

CREATE TABLE papers (
    id             BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    arxiv_id       TEXT NOT NULL UNIQUE,
    title          TEXT NOT NULL,
    abstract       TEXT NOT NULL,
    authors        TEXT[] NOT NULL,
    comment        TEXT,
    published_on   DATE NOT NULL,
    -- NULL for papers that did not come from the daily feed, e.g. older topic seeds.
    announced_on   DATE,
    s2_corpus_id   BIGINT UNIQUE,
    tldr           TEXT,
    venue          TEXT,
    citation_count INTEGER,
    embedding      VECTOR(768),
    enriched_at    TIMESTAMPTZ,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX papers_announced_on_idx ON papers (announced_on);

CREATE TABLE topics (
    id          BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name        TEXT NOT NULL UNIQUE,
    description TEXT NOT NULL DEFAULT '',
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE topic_seeds (
    topic_id   BIGINT NOT NULL REFERENCES topics (id) ON DELETE CASCADE,
    paper_id   BIGINT NOT NULL REFERENCES papers (id) ON DELETE CASCADE,
    polarity   TEXT NOT NULL CHECK (polarity IN ('positive', 'negative')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (topic_id, paper_id)
);

CREATE TABLE paper_actions (
    id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    paper_id   BIGINT NOT NULL REFERENCES papers (id) ON DELETE CASCADE,
    topic_id   BIGINT REFERENCES topics (id) ON DELETE SET NULL,
    action     TEXT NOT NULL CHECK (action IN ('saved', 'dismissed')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- migrate:down
DROP TABLE paper_actions;
DROP TABLE topic_seeds;
DROP TABLE topics;
DROP TABLE papers;
