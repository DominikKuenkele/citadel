-- migrate:up
CREATE EXTENSION IF NOT EXISTS vector;

CREATE TYPE paper_date_precision AS ENUM ('day', 'month', 'year');

CREATE TABLE settings (
    key        TEXT PRIMARY KEY,
    value      JSONB,
    updated_at TIMESTAMPTZ DEFAULT now()
);

CREATE TABLE authors (
    s2_author_id TEXT PRIMARY KEY,
    name         TEXT,
    hindex       INTEGER DEFAULT 0,
    fetched_at   TIMESTAMPTZ DEFAULT now()
);

CREATE TABLE papers (
    id                         TEXT PRIMARY KEY,
    arxiv_id                   TEXT UNIQUE,
    doi                        TEXT,
    title                      TEXT NOT NULL,
    abstract                   TEXT,
    authors                    TEXT,
    published_date             TIMESTAMPTZ,
    date_precision             paper_date_precision NOT NULL DEFAULT 'day',
    categories                 TEXT,
    url                        TEXT,
    search_document            TSVECTOR GENERATED ALWAYS AS (
        setweight(to_tsvector('simple', COALESCE(title, '')), 'A') ||
        setweight(to_tsvector('simple', COALESCE(abstract, '')), 'B') ||
        setweight(to_tsvector('simple', COALESCE(authors, '')), 'C') ||
        setweight(to_tsvector('simple', COALESCE(categories, '')), 'C')
    ) STORED
);

CREATE TABLE paper_runtime (
    paper_id                    TEXT PRIMARY KEY REFERENCES papers(id) ON DELETE CASCADE,
    venue                      TEXT,
    venue_normalized           TEXT,
    venue_tier                 REAL NOT NULL DEFAULT 0.1 CHECK (venue_tier >= 0.0 AND venue_tier <= 1.0),
    citation_count             INTEGER NOT NULL DEFAULT 0 CHECK (citation_count >= 0),
    influential_citation_count INTEGER NOT NULL DEFAULT 0 CHECK (influential_citation_count >= 0),
    max_author_hindex          INTEGER NOT NULL DEFAULT 0 CHECK (max_author_hindex >= 0),
    score_citations            REAL NOT NULL DEFAULT 0.0 CHECK (score_citations >= 0.0 AND score_citations <= 1.0),
    score_venue                REAL NOT NULL DEFAULT 0.1 CHECK (score_venue >= 0.0 AND score_venue <= 1.0),
    score_author               REAL NOT NULL DEFAULT 0.0 CHECK (score_author >= 0.0 AND score_author <= 1.0),
    score_static               REAL NOT NULL DEFAULT 0.0 CHECK (score_static >= 0.0 AND score_static <= 1.0),
    is_peer_reviewed           BOOLEAN NOT NULL DEFAULT FALSE,
    abstract_embedding         VECTOR(384),
    enriched_at                TIMESTAMPTZ,
    enrich_tried_at            TIMESTAMPTZ,
    enrich_error               TEXT,
    enrich_retry_count         SMALLINT NOT NULL DEFAULT 0 CHECK (enrich_retry_count >= 0),
    embed_tried_at             TIMESTAMPTZ,
    embed_error                TEXT
);

CREATE TABLE user_paper_bookmarks (
    user_id    TEXT NOT NULL,
    paper_id   TEXT NOT NULL REFERENCES papers(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, paper_id)
);

CREATE TABLE user_paper_stars (
    user_id    TEXT NOT NULL,
    paper_id   TEXT NOT NULL REFERENCES papers(id) ON DELETE CASCADE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, paper_id)
);

CREATE TABLE user_clusters (
    user_id    TEXT NOT NULL,
    id         TEXT NOT NULL,
    name       TEXT NOT NULL,
    keywords   TEXT[] NOT NULL DEFAULT '{}',
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, id)
);

CREATE TABLE user_paper_state (
    user_id  TEXT NOT NULL,
    paper_id TEXT NOT NULL REFERENCES papers(id) ON DELETE CASCADE,
    hidden   BOOLEAN NOT NULL DEFAULT FALSE,
    read_at  TIMESTAMPTZ,
    PRIMARY KEY (user_id, paper_id)
);

CREATE TABLE acl_collection_state (
    collection_id  TEXT PRIMARY KEY,
    loaded         BOOLEAN NOT NULL DEFAULT FALSE,
    reload_pending BOOLEAN NOT NULL DEFAULT FALSE,
    last_synced_at TIMESTAMPTZ,
    updated_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE acl_sync_state (
    id              BOOLEAN PRIMARY KEY DEFAULT TRUE CHECK (id = TRUE),
    source_revision TEXT,
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX ix_papers_arxiv_id       ON papers (arxiv_id) WHERE arxiv_id IS NOT NULL;
CREATE        INDEX ix_papers_doi            ON papers (doi);
CREATE        INDEX ix_papers_published      ON papers (published_date);
CREATE        INDEX ix_papers_search         ON papers USING GIN (search_document);
CREATE        INDEX ix_runtime_score          ON paper_runtime (score_static);
CREATE        INDEX ix_runtime_embedding_hnsw ON paper_runtime USING hnsw (abstract_embedding vector_cosine_ops) WHERE abstract_embedding IS NOT NULL;
CREATE        INDEX ix_runtime_state_new      ON paper_runtime (paper_id) WHERE abstract_embedding IS NULL AND embed_error IS NULL;
CREATE        INDEX ix_runtime_state_embedded ON paper_runtime (enrich_tried_at) WHERE abstract_embedding IS NOT NULL AND enriched_at IS NULL AND enrich_error IS NULL;
CREATE        INDEX ix_runtime_state_failed   ON paper_runtime (enrich_tried_at, enrich_retry_count) WHERE enrich_error IS NOT NULL AND enriched_at IS NULL;
CREATE        INDEX ix_runtime_enriched_at    ON paper_runtime (enriched_at) WHERE enriched_at IS NOT NULL;
CREATE        INDEX ix_user_paper_bookmarks_paper ON user_paper_bookmarks (paper_id);
CREATE        INDEX ix_user_paper_stars_paper     ON user_paper_stars (paper_id);
CREATE        INDEX ix_user_clusters_user_updated ON user_clusters (user_id, updated_at DESC);
CREATE        INDEX ix_user_paper_state_hidden     ON user_paper_state (user_id) WHERE hidden;

-- migrate:down
DROP TABLE IF EXISTS acl_sync_state;
DROP TABLE IF EXISTS acl_collection_state;
DROP TABLE IF EXISTS user_paper_state;
DROP TABLE IF EXISTS user_clusters;
DROP TABLE IF EXISTS user_paper_stars;
DROP TABLE IF EXISTS user_paper_bookmarks;
DROP TABLE IF EXISTS paper_runtime;
DROP TABLE IF EXISTS papers;
DROP TABLE IF EXISTS authors;
DROP TABLE IF EXISTS settings;
DROP TYPE IF EXISTS paper_date_precision;
