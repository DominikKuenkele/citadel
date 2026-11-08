-- migrate:up
alter table app_tokens add column last_seen_at timestamptz;

-- migrate:down
alter table app_tokens drop column last_seen_at;
