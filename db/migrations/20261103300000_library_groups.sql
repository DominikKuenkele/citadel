-- migrate:up
-- A user's groups of library papers, nested like folders. Deleting a group deletes the
-- groups below it; the papers stay in the library if anything else holds them there.
CREATE TABLE library_groups (
    id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id    BIGINT NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    parent_id  BIGINT REFERENCES library_groups (id) ON DELETE CASCADE,
    name       TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE NULLS NOT DISTINCT (user_id, parent_id, name)
);

CREATE TABLE entry_groups (
    user_id  BIGINT NOT NULL,
    paper_id BIGINT NOT NULL,
    group_id BIGINT NOT NULL REFERENCES library_groups (id) ON DELETE CASCADE,
    PRIMARY KEY (user_id, paper_id, group_id),
    FOREIGN KEY (user_id, paper_id) REFERENCES library_entries (user_id, paper_id) ON DELETE CASCADE
);
CREATE INDEX entry_groups_group_id_idx ON entry_groups (group_id);

-- migrate:down
DROP TABLE entry_groups;
DROP TABLE library_groups;
