-- migrate:up
-- The server keeps papers, vectors and fits in memory and reads only what changed since.
-- Stamps are the transaction's start, which a sync reading from the oldest running
-- transaction's start can't miss.
create function stamp_change() returns trigger language plpgsql as $$
begin
  new.changed_at := now();
  return new;
end $$;

alter table papers add column changed_at timestamptz not null default now();
create index papers_changed_at_idx on papers (changed_at);
create trigger papers_changed before update on papers for each row
when ((old.published_on, old.citation_count, old.author_reputation, old.venue_key, old.imported, old.title, old.authors,
       old.acl_id, old.venue, old.s2_venue)
      is distinct from (new.published_on, new.citation_count, new.author_reputation, new.venue_key, new.imported, new.title,
       new.authors, new.acl_id, new.venue, new.s2_venue))
execute function stamp_change();

alter table paper_embeddings add column changed_at timestamptz not null default now();
create index paper_embeddings_changed_at_idx on paper_embeddings (changed_at);
create trigger paper_embeddings_changed before update on paper_embeddings for each row
when ((old.model, old.embedding) is distinct from (new.model, new.embedding))
execute function stamp_change();

create table removed_papers (
    paper_id bigint primary key,
    removed_at timestamptz not null default now()
);
create index removed_papers_removed_at_idx on removed_papers (removed_at);

create function note_removed_papers() returns trigger language plpgsql as $$
begin
  insert into removed_papers (paper_id) select id from gone
  on conflict (paper_id) do update set removed_at = now();
  return null;
end $$;

create trigger papers_removed after delete on papers
referencing old table as gone for each statement execute function note_removed_papers();

alter table topics add column fits_changed_at timestamptz not null default now();

create function stamp_refit() returns trigger language plpgsql as $$
begin
  update topics set fits_changed_at = now() where id in (select topic_id from changed);
  return null;
end $$;

create trigger topic_fits_added after insert on topic_fits
referencing new table as changed for each statement execute function stamp_refit();
create trigger topic_fits_removed after delete on topic_fits
referencing old table as changed for each statement execute function stamp_refit();

-- Memory ranks word searches, so the words needn't be stored in every row.
drop index papers_search_idx;
alter table papers drop column search;
drop function paper_search_document;
create function paper_words(title text, abstract text, authors text[]) returns tsvector
language sql immutable parallel safe
return to_tsvector('simple', title || ' ' || abstract || ' ' || array_to_string(authors, ' '));
create index papers_words_idx on papers using gin (paper_words(title, abstract, authors));

-- A whole book stays within a tsvector's limit.
drop index file_texts_search_idx;
alter table file_texts drop column search;
create function file_words(text text) returns tsvector
language sql immutable parallel safe
return to_tsvector('simple', left(text, 500000));
create index file_texts_words_idx on file_texts using gin (file_words(text));

-- An OpenAlex source's lowest venue name, which names its aliases, comes from the index alone.
drop index papers_oa_source_id_idx;
create index papers_oa_source_venue_idx on papers (oa_source_id, oa_venue);

-- migrate:down
drop index papers_oa_source_venue_idx;
create index papers_oa_source_id_idx on papers (oa_source_id);
drop index file_texts_words_idx;
drop function file_words;
alter table file_texts add column search tsvector generated always as (to_tsvector('simple', left(text, 500000))) stored;
create index file_texts_search_idx on file_texts using gin (search);

drop index papers_words_idx;
drop function paper_words;
create function paper_search_document(title text, abstract text, authors text[]) returns tsvector
language sql immutable parallel safe
return setweight(to_tsvector('simple', title), 'A') || setweight(to_tsvector('simple', abstract), 'B')
  || setweight(to_tsvector('simple', array_to_string(authors, ' ')), 'C');
alter table papers add column search tsvector generated always as (paper_search_document(title, abstract, authors)) stored not null;
create index papers_search_idx on papers using gin (search);

drop trigger topic_fits_removed on topic_fits;
drop trigger topic_fits_added on topic_fits;
drop function stamp_refit;
alter table topics drop column fits_changed_at;
drop trigger papers_removed on papers;
drop function note_removed_papers;
drop table removed_papers;
drop trigger paper_embeddings_changed on paper_embeddings;
alter table paper_embeddings drop column changed_at;
drop trigger papers_changed on papers;
alter table papers drop column changed_at;
drop function stamp_change;
