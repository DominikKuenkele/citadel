-- migrate:up
-- h-indexes in author order (NULL where S2 doesn't know one) for display, and their
-- position-weighted mean for scoring, so lists don't decode an array per paper.
ALTER TABLE papers ADD COLUMN author_h_indexes INTEGER[];
ALTER TABLE papers ADD COLUMN author_reputation DOUBLE PRECISION;

ALTER TABLE score_weights DROP CONSTRAINT score_weights_component_check;
ALTER TABLE score_weights ADD CONSTRAINT score_weights_component_check
    CHECK (component IN ('topic', 'recency', 'citations', 'authors'));
INSERT INTO score_weights (component, weight) VALUES ('authors', 0.1);

-- migrate:down
DELETE FROM score_weights WHERE component = 'authors';
ALTER TABLE score_weights DROP CONSTRAINT score_weights_component_check;
ALTER TABLE score_weights ADD CONSTRAINT score_weights_component_check
    CHECK (component IN ('topic', 'recency', 'citations'));
ALTER TABLE papers DROP COLUMN author_reputation;
ALTER TABLE papers DROP COLUMN author_h_indexes;
