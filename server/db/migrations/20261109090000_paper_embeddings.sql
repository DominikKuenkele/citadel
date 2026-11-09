-- migrate:up
-- Inline in every row, the vectors tripled what each read of the whole table had to load,
-- although only topic fit uses them. Kept inline here, so comparing them stays one read.
create table paper_embeddings (
    paper_id bigint primary key references papers (id) on delete cascade,
    model text not null,
    embedding vector(768) not null
);
alter table paper_embeddings alter column embedding set storage plain;

insert into paper_embeddings (paper_id, model, embedding)
select id, coalesce(embedding_model, 'unknown'), embedding from papers where embedding is not null;

alter table papers drop column embedding, drop column embedding_model;

-- What scales citations and reputation, found without reading the whole table.
create index papers_citation_count_idx on papers (citation_count) where not imported;
create index papers_author_reputation_idx on papers (author_reputation) where not imported;

-- migrate:down
drop index papers_author_reputation_idx;
drop index papers_citation_count_idx;
alter table papers add column embedding vector(768), add column embedding_model text;
alter table papers alter column embedding set storage plain;
update papers p set embedding = e.embedding, embedding_model = e.model from paper_embeddings e where e.paper_id = p.id;
drop table paper_embeddings;
