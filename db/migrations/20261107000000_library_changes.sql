-- migrate:up
-- What devices have to catch up on: the last change to each paper of a user's library. Triggers
-- fill it, so that imports, merges and cascading deletes count too. Papers that left the library
-- or no longer exist stay listed, as that is how a device learns they are gone.
CREATE SEQUENCE library_revisions;

CREATE TABLE library_changes (
    user_id  BIGINT NOT NULL,
    paper_id BIGINT NOT NULL,
    revision BIGINT NOT NULL,
    PRIMARY KEY (user_id, paper_id)
);
CREATE INDEX library_changes_revision_idx ON library_changes (user_id, revision);

-- The lock keeps a user's revisions in commit order, or a device reading between two commits
-- would step over the one with the lower number.
CREATE FUNCTION library_changed() RETURNS trigger AS $$
DECLARE
    changed RECORD := CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
BEGIN
    PERFORM pg_advisory_xact_lock(changed.user_id);
    INSERT INTO library_changes (user_id, paper_id, revision)
    VALUES (changed.user_id, changed.paper_id, nextval('library_revisions'))
    ON CONFLICT (user_id, paper_id) DO UPDATE SET revision = excluded.revision;
    RETURN NULL;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER library_entries_changed AFTER INSERT OR UPDATE OR DELETE ON library_entries
    FOR EACH ROW EXECUTE FUNCTION library_changed();
CREATE TRIGGER entry_groups_changed AFTER INSERT OR UPDATE OR DELETE ON entry_groups
    FOR EACH ROW EXECUTE FUNCTION library_changed();
CREATE TRIGGER paper_files_changed AFTER INSERT OR UPDATE OR DELETE ON paper_files
    FOR EACH ROW EXECUTE FUNCTION library_changed();

-- migrate:down
DROP TRIGGER paper_files_changed ON paper_files;
DROP TRIGGER entry_groups_changed ON entry_groups;
DROP TRIGGER library_entries_changed ON library_entries;
DROP FUNCTION library_changed();
DROP TABLE library_changes;
DROP SEQUENCE library_revisions;
