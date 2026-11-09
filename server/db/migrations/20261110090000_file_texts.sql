-- migrate:up
-- The text of stored PDFs, by file, for searching them and for assistants to read.
create table file_texts (
    sha256 text primary key,
    text text not null,
    -- Without a text layer, as scans are: not tried again.
    failed boolean not null default false,
    -- Searched like titles and abstracts (paper_search_query); a whole book stays within a
    -- tsvector's limit.
    search tsvector generated always as (to_tsvector('simple', left(text, 500000))) stored,
    extracted_at timestamptz not null default now()
);

create index file_texts_search_idx on file_texts using gin (search);

-- migrate:down
drop table file_texts;
