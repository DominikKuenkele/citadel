-- migrate:up
-- A device signing in again replaces its own token, never an assistant's of the same name.
alter table app_tokens add column kind text not null default 'device' check (kind in ('device', 'assistant'));

-- migrate:down
alter table app_tokens drop column kind;
