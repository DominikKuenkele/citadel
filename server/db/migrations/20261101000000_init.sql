-- migrate:up
-- The whole schema as of the first deployment; later changes are migrations of their own.

CREATE EXTENSION IF NOT EXISTS vector WITH SCHEMA public;

CREATE FUNCTION public.library_changed() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    changed RECORD := CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
BEGIN
    PERFORM pg_advisory_xact_lock(changed.user_id);
    INSERT INTO library_changes (user_id, paper_id, revision)
    VALUES (changed.user_id, changed.paper_id, nextval('library_revisions'))
    ON CONFLICT (user_id, paper_id) DO UPDATE SET revision = excluded.revision;
    RETURN NULL;
END;
$$;

CREATE FUNCTION public.paper_search_document(title text, abstract text, authors text[]) RETURNS tsvector
    LANGUAGE sql IMMUTABLE PARALLEL SAFE
    RETURN ((setweight(to_tsvector('simple'::regconfig, title), 'A'::"char") || setweight(to_tsvector('simple'::regconfig, abstract), 'B'::"char")) || setweight(to_tsvector('simple'::regconfig, array_to_string(authors, ' '::text)), 'C'::"char"));

CREATE FUNCTION public.paper_search_query(query text) RETURNS tsquery
    LANGUAGE sql IMMUTABLE PARALLEL SAFE
    RETURN (SELECT to_tsquery('simple'::regconfig, string_agg((quote_literal(word.word) || ':*'::text), ' & '::text)) AS to_tsquery FROM regexp_split_to_table(lower(paper_search_query.query), '[^[:alnum:]]+'::text) word(word) WHERE (word.word <> ''::text));

CREATE TABLE public.app_logins (
    code_hash text NOT NULL,
    user_id bigint NOT NULL,
    device text NOT NULL,
    challenge text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.app_tokens (
    id bigint NOT NULL,
    user_id bigint NOT NULL,
    name text NOT NULL,
    hash text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    last_seen_at timestamp with time zone
);

ALTER TABLE public.app_tokens ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.app_tokens_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE public.citation_keys (
    user_id bigint NOT NULL,
    paper_id bigint NOT NULL,
    key text NOT NULL
);

CREATE TABLE public.entry_groups (
    user_id bigint NOT NULL,
    paper_id bigint NOT NULL,
    group_id bigint NOT NULL
);

CREATE TABLE public.imported_entries (
    user_id bigint NOT NULL,
    paper_id bigint NOT NULL,
    bibtex text NOT NULL,
    imported_at timestamp with time zone DEFAULT now() NOT NULL
);

CREATE TABLE public.library_changes (
    user_id bigint NOT NULL,
    paper_id bigint NOT NULL,
    revision bigint NOT NULL
);

CREATE TABLE public.library_entries (
    user_id bigint NOT NULL,
    paper_id bigint NOT NULL,
    status text,
    starred boolean DEFAULT false NOT NULL,
    added_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT library_entries_status_check CHECK ((status = ANY (ARRAY['to-read'::text, 'read'::text])))
);

CREATE TABLE public.library_groups (
    id bigint NOT NULL,
    user_id bigint NOT NULL,
    parent_id bigint,
    name text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    "position" integer DEFAULT 0 NOT NULL
);

ALTER TABLE public.library_groups ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.library_groups_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE SEQUENCE public.library_revisions
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

CREATE TABLE public.merge_requests (
    dup_id bigint NOT NULL,
    keep_id bigint NOT NULL
);

CREATE SEQUENCE public.paper_file_revisions
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

CREATE TABLE public.paper_files (
    user_id bigint NOT NULL,
    paper_id bigint NOT NULL,
    kind text NOT NULL,
    sha256 text NOT NULL,
    size bigint NOT NULL,
    source text NOT NULL,
    detail text,
    added_at timestamp with time zone DEFAULT now() NOT NULL,
    revision bigint DEFAULT nextval('public.paper_file_revisions'::regclass) NOT NULL,
    deleted boolean DEFAULT false NOT NULL,
    CONSTRAINT paper_files_kind_check CHECK ((kind = 'pdf'::text)),
    CONSTRAINT paper_files_source_check CHECK ((source = ANY (ARRAY['anthology'::text, 'arxiv'::text, 'upload'::text])))
);

CREATE TABLE public.papers (
    id bigint NOT NULL,
    arxiv_id text,
    title text NOT NULL,
    abstract text NOT NULL,
    authors text[] NOT NULL,
    comment text,
    published_on date NOT NULL,
    s2_corpus_id bigint,
    venue text,
    s2_citation_count integer,
    embedding public.vector(768),
    enriched_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    search tsvector GENERATED ALWAYS AS (public.paper_search_document(title, abstract, authors)) STORED NOT NULL,
    refreshed_at timestamp with time zone,
    s2_author_h_indexes integer[],
    author_reputation double precision,
    acl_id text,
    date_precision text DEFAULT 'day'::text NOT NULL,
    s2_venue text,
    looked_up_at timestamp with time zone,
    embedding_model text,
    doi text,
    oa_work_id text,
    oa_looked_up_at timestamp with time zone,
    oa_citation_count integer,
    oa_venue text,
    oa_author_h_indexes integer[],
    citation_count integer,
    author_h_indexes integer[],
    venue_key text,
    oa_source_id text,
    acl_bibtex text,
    imported boolean DEFAULT false NOT NULL,
    CONSTRAINT papers_date_precision_check CHECK ((date_precision = ANY (ARRAY['day'::text, 'month'::text, 'year'::text]))),
    CONSTRAINT papers_identity_check CHECK (((arxiv_id IS NOT NULL) OR (acl_id IS NOT NULL) OR (s2_corpus_id IS NOT NULL) OR (doi IS NOT NULL) OR imported))
);
ALTER TABLE ONLY public.papers ALTER COLUMN embedding SET STORAGE PLAIN;

ALTER TABLE public.papers ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.papers_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE public.pipeline_runs (
    stage text NOT NULL,
    finished_at timestamp with time zone NOT NULL,
    error text
);

CREATE TABLE public.score_weights (
    component text NOT NULL,
    weight double precision NOT NULL,
    user_id bigint NOT NULL,
    CONSTRAINT score_weights_component_check CHECK ((component = ANY (ARRAY['topic'::text, 'recency'::text, 'citations'::text, 'authors'::text, 'venue'::text]))),
    CONSTRAINT score_weights_weight_check CHECK ((weight >= (0)::double precision))
);

CREATE TABLE public.source_states (
    source text NOT NULL,
    etag text,
    checked_at timestamp with time zone NOT NULL
);

CREATE TABLE public.topic_seeds (
    topic_id bigint NOT NULL,
    paper_id bigint NOT NULL,
    polarity text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT topic_seeds_polarity_check CHECK ((polarity = ANY (ARRAY['positive'::text, 'negative'::text])))
);

CREATE TABLE public.topics (
    id bigint NOT NULL,
    name text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    user_id bigint NOT NULL
);

ALTER TABLE public.topics ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.topics_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE public.users (
    id bigint NOT NULL,
    subject text,
    name text DEFAULT ''::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE public.users ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.users_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

CREATE TABLE public.venue_aliases (
    source text NOT NULL,
    source_id text NOT NULL,
    venue text NOT NULL,
    papers integer NOT NULL,
    share double precision NOT NULL,
    manual boolean DEFAULT false NOT NULL,
    learned_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT venue_aliases_source_check CHECK ((source = ANY (ARRAY['s2'::text, 'openalex'::text])))
);

CREATE TABLE public.venue_tiers (
    venue text NOT NULL,
    tier text NOT NULL,
    CONSTRAINT venue_tiers_tier_check CHECK ((tier = ANY (ARRAY['tier1'::text, 'tier2'::text, 'workshop'::text, 'preprint'::text])))
);

CREATE TABLE public.venues (
    name text NOT NULL,
    query text NOT NULL,
    backfilled boolean DEFAULT false NOT NULL,
    harvested_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

ALTER TABLE ONLY public.app_logins
    ADD CONSTRAINT app_logins_pkey PRIMARY KEY (code_hash);

ALTER TABLE ONLY public.app_tokens
    ADD CONSTRAINT app_tokens_hash_key UNIQUE (hash);

ALTER TABLE ONLY public.app_tokens
    ADD CONSTRAINT app_tokens_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.citation_keys
    ADD CONSTRAINT citation_keys_key_key UNIQUE (user_id, key) DEFERRABLE INITIALLY DEFERRED;

ALTER TABLE ONLY public.citation_keys
    ADD CONSTRAINT citation_keys_pkey PRIMARY KEY (user_id, paper_id);

ALTER TABLE ONLY public.entry_groups
    ADD CONSTRAINT entry_groups_pkey PRIMARY KEY (user_id, paper_id, group_id);

ALTER TABLE ONLY public.imported_entries
    ADD CONSTRAINT imported_entries_pkey PRIMARY KEY (user_id, paper_id);

ALTER TABLE ONLY public.library_changes
    ADD CONSTRAINT library_changes_pkey PRIMARY KEY (user_id, paper_id);

ALTER TABLE ONLY public.library_entries
    ADD CONSTRAINT library_entries_pkey PRIMARY KEY (user_id, paper_id);

ALTER TABLE ONLY public.library_groups
    ADD CONSTRAINT library_groups_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.library_groups
    ADD CONSTRAINT library_groups_user_id_parent_id_name_key UNIQUE NULLS NOT DISTINCT (user_id, parent_id, name);

ALTER TABLE ONLY public.merge_requests
    ADD CONSTRAINT merge_requests_pkey PRIMARY KEY (dup_id);

ALTER TABLE ONLY public.paper_files
    ADD CONSTRAINT paper_files_pkey PRIMARY KEY (user_id, paper_id, kind);

ALTER TABLE ONLY public.papers
    ADD CONSTRAINT papers_acl_id_key UNIQUE (acl_id);

ALTER TABLE ONLY public.papers
    ADD CONSTRAINT papers_arxiv_id_key UNIQUE (arxiv_id);

ALTER TABLE ONLY public.papers
    ADD CONSTRAINT papers_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.pipeline_runs
    ADD CONSTRAINT pipeline_runs_pkey PRIMARY KEY (stage);

ALTER TABLE ONLY public.score_weights
    ADD CONSTRAINT score_weights_pkey PRIMARY KEY (user_id, component);

ALTER TABLE ONLY public.source_states
    ADD CONSTRAINT source_states_pkey PRIMARY KEY (source);

ALTER TABLE ONLY public.topic_seeds
    ADD CONSTRAINT topic_seeds_pkey PRIMARY KEY (topic_id, paper_id);

ALTER TABLE ONLY public.topics
    ADD CONSTRAINT topics_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.topics
    ADD CONSTRAINT topics_user_id_name_key UNIQUE (user_id, name);

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_pkey PRIMARY KEY (id);

ALTER TABLE ONLY public.users
    ADD CONSTRAINT users_subject_key UNIQUE (subject);

ALTER TABLE ONLY public.venue_aliases
    ADD CONSTRAINT venue_aliases_pkey PRIMARY KEY (source, source_id);

ALTER TABLE ONLY public.venue_tiers
    ADD CONSTRAINT venue_tiers_pkey PRIMARY KEY (venue);

ALTER TABLE ONLY public.venues
    ADD CONSTRAINT venues_pkey PRIMARY KEY (name);

CREATE INDEX app_tokens_user_id_idx ON public.app_tokens USING btree (user_id);

CREATE INDEX entry_groups_group_id_idx ON public.entry_groups USING btree (group_id);

CREATE INDEX library_changes_revision_idx ON public.library_changes USING btree (user_id, revision);

CREATE INDEX paper_files_revision_idx ON public.paper_files USING btree (user_id, revision);

CREATE INDEX papers_doi_idx ON public.papers USING btree (doi);

CREATE INDEX papers_oa_source_id_idx ON public.papers USING btree (oa_source_id);

CREATE INDEX papers_oa_work_id_idx ON public.papers USING btree (oa_work_id);

CREATE INDEX papers_published_on_idx ON public.papers USING btree (published_on);

CREATE INDEX papers_s2_corpus_id_idx ON public.papers USING btree (s2_corpus_id);

CREATE INDEX papers_s2_venue_idx ON public.papers USING btree (s2_venue);

CREATE INDEX papers_search_idx ON public.papers USING gin (search);

CREATE INDEX papers_venue_key_idx ON public.papers USING btree (venue_key);

CREATE TRIGGER entry_groups_changed AFTER INSERT OR DELETE OR UPDATE ON public.entry_groups FOR EACH ROW EXECUTE FUNCTION public.library_changed();

CREATE TRIGGER library_entries_changed AFTER INSERT OR DELETE OR UPDATE ON public.library_entries FOR EACH ROW EXECUTE FUNCTION public.library_changed();

CREATE TRIGGER paper_files_changed AFTER INSERT OR DELETE OR UPDATE ON public.paper_files FOR EACH ROW EXECUTE FUNCTION public.library_changed();

ALTER TABLE ONLY public.app_logins
    ADD CONSTRAINT app_logins_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.app_tokens
    ADD CONSTRAINT app_tokens_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.citation_keys
    ADD CONSTRAINT citation_keys_paper_id_fkey FOREIGN KEY (paper_id) REFERENCES public.papers(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.citation_keys
    ADD CONSTRAINT citation_keys_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.entry_groups
    ADD CONSTRAINT entry_groups_group_id_fkey FOREIGN KEY (group_id) REFERENCES public.library_groups(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.entry_groups
    ADD CONSTRAINT entry_groups_user_id_paper_id_fkey FOREIGN KEY (user_id, paper_id) REFERENCES public.library_entries(user_id, paper_id) ON DELETE CASCADE;

ALTER TABLE ONLY public.imported_entries
    ADD CONSTRAINT imported_entries_paper_id_fkey FOREIGN KEY (paper_id) REFERENCES public.papers(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.imported_entries
    ADD CONSTRAINT imported_entries_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.library_entries
    ADD CONSTRAINT library_entries_paper_id_fkey FOREIGN KEY (paper_id) REFERENCES public.papers(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.library_entries
    ADD CONSTRAINT library_entries_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.library_groups
    ADD CONSTRAINT library_groups_parent_id_fkey FOREIGN KEY (parent_id) REFERENCES public.library_groups(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.library_groups
    ADD CONSTRAINT library_groups_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.merge_requests
    ADD CONSTRAINT merge_requests_dup_id_fkey FOREIGN KEY (dup_id) REFERENCES public.papers(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.merge_requests
    ADD CONSTRAINT merge_requests_keep_id_fkey FOREIGN KEY (keep_id) REFERENCES public.papers(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.paper_files
    ADD CONSTRAINT paper_files_paper_id_fkey FOREIGN KEY (paper_id) REFERENCES public.papers(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.paper_files
    ADD CONSTRAINT paper_files_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.score_weights
    ADD CONSTRAINT score_weights_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.topic_seeds
    ADD CONSTRAINT topic_seeds_paper_id_fkey FOREIGN KEY (paper_id) REFERENCES public.papers(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.topic_seeds
    ADD CONSTRAINT topic_seeds_topic_id_fkey FOREIGN KEY (topic_id) REFERENCES public.topics(id) ON DELETE CASCADE;

ALTER TABLE ONLY public.topics
    ADD CONSTRAINT topics_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.users(id) ON DELETE CASCADE;

-- Venues without a tier count as workshops in the Anthology and as preprints elsewhere.
INSERT INTO public.venue_tiers (venue, tier) VALUES
    ('acl', 'tier1'), ('emnlp', 'tier1'), ('naacl', 'tier1'), ('tacl', 'tier1'), ('cl', 'tier1'),
    ('eacl', 'tier2'), ('aacl', 'tier2'), ('coling', 'tier2'), ('findings', 'tier2'), ('conll', 'tier2');

-- The first to sign in takes over this user, and with it the default weights.
INSERT INTO public.users (subject) VALUES (NULL);
INSERT INTO public.score_weights (component, weight, user_id)
SELECT component, weight, (SELECT min(id) FROM public.users)
FROM (VALUES ('topic', 0.6), ('recency', 0.3), ('citations', 0.1), ('authors', 0.1)) AS defaults (component, weight);

-- migrate:down
DROP TABLE public.app_logins, public.app_tokens, public.citation_keys, public.entry_groups,
    public.imported_entries, public.library_changes, public.library_entries, public.library_groups,
    public.merge_requests, public.paper_files, public.papers, public.pipeline_runs,
    public.score_weights, public.source_states, public.topic_seeds, public.topics, public.users,
    public.venue_aliases, public.venue_tiers, public.venues CASCADE;
DROP SEQUENCE public.library_revisions, public.paper_file_revisions;
DROP FUNCTION public.library_changed(), public.paper_search_document(text, text, text[]), public.paper_search_query(text);
DROP EXTENSION vector;
