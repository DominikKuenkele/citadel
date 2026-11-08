-- migrate:up
-- The paper list reads the whole collection in one query, which JIT compiles anew each time,
-- costing more than it runs.
do $$ begin execute format('alter database %I set jit = off', current_database()); end $$;

-- migrate:down
do $$ begin execute format('alter database %I reset jit', current_database()); end $$;
