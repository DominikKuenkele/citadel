-- migrate:up
-- Papers refreshed together would fall due together again, so each waits 20 hours plus up
-- to 8 more by its id, which spreads a window of refreshes over 8 hours.
create function citations_due(last_refreshed timestamptz, paper_id bigint, as_of timestamptz) returns boolean
language sql stable parallel safe
return last_refreshed < as_of - interval '20 hours' - make_interval(secs => paper_id % 28800);

-- migrate:down
drop function citations_due;
