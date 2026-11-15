-- migrate:up
drop function citations_due;
create index papers_refresh_due on papers ((coalesce(refreshed_at, enriched_at))) where enriched_at is not null;
create index papers_refreshed_at on papers (refreshed_at);

-- migrate:down
drop index papers_refreshed_at;
drop index papers_refresh_due;
create function citations_due(last_refreshed timestamptz, paper_id bigint, as_of timestamptz) returns boolean
language sql stable parallel safe
return last_refreshed < as_of - interval '20 hours' - make_interval(secs => paper_id % 28800);
