-- migrate:up
-- Words are indexed unstemmed because the search matches every query word as a
-- prefix ("transl" finds translation, translating, ...); a stemmed index would store
-- "translat" and no longer match the prefix "translation".
-- array_to_string is only STABLE because element types could have locale-dependent
-- output; for text[] it is immutable, which a generated column requires.
CREATE FUNCTION paper_search_document(title TEXT, abstract TEXT, authors TEXT[]) RETURNS TSVECTOR
LANGUAGE SQL IMMUTABLE PARALLEL SAFE
RETURN setweight(to_tsvector('simple', title), 'A')
    || setweight(to_tsvector('simple', abstract), 'B')
    || setweight(to_tsvector('simple', array_to_string(authors, ' ')), 'C');

-- Every word of the query has to match as a prefix; NULL when the query has no words.
CREATE FUNCTION paper_search_query(query TEXT) RETURNS TSQUERY
LANGUAGE SQL IMMUTABLE PARALLEL SAFE
RETURN (
    SELECT to_tsquery('simple', string_agg(quote_literal(word) || ':*', ' & '))
    FROM regexp_split_to_table(lower(query), '[^[:alnum:]]+') AS word
    WHERE word <> ''
);

ALTER TABLE papers ADD COLUMN search TSVECTOR NOT NULL
    GENERATED ALWAYS AS (paper_search_document(title, abstract, authors)) STORED;
CREATE INDEX papers_search_idx ON papers USING GIN (search);

-- migrate:down
ALTER TABLE papers DROP COLUMN search;
DROP FUNCTION paper_search_query;
DROP FUNCTION paper_search_document;
