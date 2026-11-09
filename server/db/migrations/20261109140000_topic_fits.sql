-- migrate:up
-- Comparing every paper with every seed on each request took seconds; the fits are kept
-- instead and refreshed when seeds or vectors change.
create table topic_fits (
    topic_id bigint not null references topics (id) on delete cascade,
    paper_id bigint not null references papers (id) on delete cascade,
    positive double precision not null,
    negative double precision,
    primary key (topic_id, paper_id)
);

with seeds as materialized (
  select s.topic_id, e.paper_id as id, s.polarity, e.embedding, e.model
  from topic_seeds s join paper_embeddings e on e.paper_id = s.paper_id
)
insert into topic_fits (topic_id, paper_id, positive, negative)
select t.topic_id, e.paper_id, sims.positive, sims.negative
from (select distinct topic_id from seeds) t
cross join paper_embeddings e
cross join lateral (
  select max(1 - (e.embedding <=> seeds.embedding)) filter (where seeds.polarity = 'positive') as positive,
         max(1 - (e.embedding <=> seeds.embedding)) filter (where seeds.polarity = 'negative') as negative
  from seeds where seeds.topic_id = t.topic_id and seeds.id <> e.paper_id and seeds.model = e.model
) sims
where sims.positive is not null;

-- migrate:down
drop table topic_fits;
