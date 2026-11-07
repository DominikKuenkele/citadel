-- migrate:up
CREATE TABLE score_weights (
    component TEXT PRIMARY KEY CHECK (component IN ('topic', 'recency', 'citations')),
    weight    DOUBLE PRECISION NOT NULL CHECK (weight >= 0)
);

INSERT INTO score_weights (component, weight) VALUES ('topic', 0.6), ('recency', 0.3), ('citations', 0.1);

-- migrate:down
DROP TABLE score_weights;
