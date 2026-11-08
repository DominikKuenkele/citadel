-- migrate:up
-- DOIs that came as a link or with "doi:" in front, which OpenAlex takes for a filter of its own.
update papers
set doi = lower(regexp_replace(doi, '^\s*(doi:\s*|https?://(dx\.)?doi\.org/)', '', 'i'))
where doi !~ '^10\.';

-- migrate:down
