-- migrate:up
-- Not in WHEN: pg_restore's empty search_path can't find pgvector's =.
drop trigger paper_embeddings_changed on paper_embeddings;
create function stamp_embedding_change() returns trigger language plpgsql set search_path = public as $$
begin
  if (old.model, old.embedding) is distinct from (new.model, new.embedding) then
    new.changed_at := now();
  end if;
  return new;
end $$;
create trigger paper_embeddings_changed before update on paper_embeddings for each row
execute function stamp_embedding_change();

-- migrate:down
drop trigger paper_embeddings_changed on paper_embeddings;
drop function stamp_embedding_change;
create trigger paper_embeddings_changed before update on paper_embeddings for each row
when ((old.model, old.embedding) is distinct from (new.model, new.embedding))
execute function stamp_change();
