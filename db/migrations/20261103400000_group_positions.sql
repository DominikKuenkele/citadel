-- migrate:up
-- Groups keep the order they are dragged into among their siblings.
ALTER TABLE library_groups ADD COLUMN position INTEGER NOT NULL DEFAULT 0;
UPDATE library_groups g SET position = ordered.position
FROM (SELECT id, row_number() OVER (PARTITION BY user_id, parent_id ORDER BY name) - 1 AS position FROM library_groups) AS ordered
WHERE ordered.id = g.id;

-- migrate:down
ALTER TABLE library_groups DROP COLUMN position;
