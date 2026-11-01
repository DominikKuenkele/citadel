{-# LANGUAGE QuasiQuotes #-}

module Citadel.Db.Papers
  ( Stats (..),
    stats,
    missingArxivIds,
    insertPaper,
    paperIdByArxivId,
    unenrichedArxivIds,
    saveEnrichment,
    candidates,
    savedPapers,
  )
where

import Citadel.Domain.ArxivId (ArxivId, arxivIdText, parseArxivId)
import Citadel.Domain.Digest (Candidate (..), Similarity (..))
import Citadel.Domain.Paper (ArxivPaper (..), Enrichment (..), StoredPaper (..))
import Citadel.Domain.Topic (parsePolarity)
import Data.Foldable (toList)
import Data.Int (Int32, Int64)
import Data.Maybe (mapMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (Day)
import Data.Vector (Vector)
import Data.Vector qualified as Vector
import Hasql.Session (Session)
import Hasql.Session qualified as Session
import Hasql.TH (maybeStatement, resultlessStatement, singletonStatement, vectorStatement)

data Stats = Stats
  { papers :: Int64,
    pendingEnrichment :: Int64,
    withEmbedding :: Int64,
    latestAnnouncement :: Maybe Day
  }

stats :: Session Stats
stats = do
  (papers, pendingEnrichment, withEmbedding, latestAnnouncement) <-
    Session.statement
      ()
      [singletonStatement|
        select count(*) :: int8,
               count(*) filter (where enriched_at is null) :: int8,
               count(embedding) :: int8,
               max(announced_on) :: date?
        from papers
      |]
  pure Stats {papers, pendingEnrichment, withEmbedding, latestAnnouncement}

missingArxivIds :: [ArxivId] -> Session (Vector Text)
missingArxivIds ids =
  Session.statement
    (Vector.fromList (map arxivIdText ids))
    [vectorStatement|
      select candidate.id :: text
      from unnest($1 :: text[]) as candidate (id)
      where not exists (select 1 from papers where papers.arxiv_id = candidate.id)
    |]

insertPaper :: Maybe Day -> ArxivPaper -> Session ()
insertPaper announcedOn paper =
  Session.statement
    ( arxivIdText paper.arxivId,
      paper.title,
      paper.abstract,
      Vector.fromList paper.authors,
      paper.comment,
      paper.publishedOn,
      announcedOn
    )
    [resultlessStatement|
      insert into papers (arxiv_id, title, abstract, authors, comment, published_on, announced_on)
      values ($1 :: text, $2 :: text, $3 :: text, $4 :: text[], $5 :: text?, $6 :: date, $7 :: date?)
      on conflict (arxiv_id) do nothing
    |]

paperIdByArxivId :: ArxivId -> Session (Maybe Int64)
paperIdByArxivId arxivId =
  Session.statement
    (arxivIdText arxivId)
    [maybeStatement| select id :: int8 from papers where arxiv_id = $1 :: text |]

unenrichedArxivIds :: Int32 -> Session (Vector Text)
unenrichedArxivIds limit =
  Session.statement
    limit
    [vectorStatement|
      select arxiv_id :: text from papers where enriched_at is null order by id limit $1 :: int4
    |]

-- Ranking needs the embedding, so a paper without one stays pending and is looked up again.
saveEnrichment :: ArxivId -> Enrichment -> Session ()
saveEnrichment arxivId enrichment =
  Session.statement
    ( arxivIdText arxivId,
      enrichment.corpusId,
      enrichment.tldr,
      enrichment.venue,
      enrichment.citationCount,
      vectorLiteral <$> enrichment.embedding
    )
    [resultlessStatement|
      update papers
      set s2_corpus_id = $2 :: int8,
          tldr = $3 :: text?,
          venue = $4 :: text?,
          citation_count = $5 :: int4,
          embedding = ($6 :: text?) :: vector,
          enriched_at = case when $6 :: text? is null then null else now() end
      where arxiv_id = $1 :: text
    |]

-- A paper is never compared with itself, so saving it doesn't inflate its own score.
candidates :: Day -> Session [Candidate]
candidates day = do
  rows <-
    Session.statement
      day
      [vectorStatement|
        select p.id :: int8, p.arxiv_id :: text, p.title :: text, p.abstract :: text, p.authors :: text[],
               p.comment :: text?, p.venue :: text?, p.tldr :: text?, p.citation_count :: int4?,
               s.topic_id :: int8,
               max(1 - (p.embedding <=> seed.embedding)) filter (where s.polarity = 'positive') :: float8?,
               max(1 - (p.embedding <=> seed.embedding)) filter (where s.polarity = 'negative') :: float8?,
               (select own.polarity from topic_seeds own where own.topic_id = s.topic_id and own.paper_id = p.id) :: text?
        from papers p
        cross join topic_seeds s
        join papers seed on seed.id = s.paper_id and seed.id <> p.id
        where p.announced_on = $1 :: date and p.embedding is not null and seed.embedding is not null
        group by p.id, s.topic_id
      |]
  pure (mapMaybe candidate (toList rows))
  where
    candidate (paperId, arxivId, title, abstract, authors, comment, venue, tldr, citationCount, topicId, positive, negative, verdict) = do
      paper <- storedPaper (paperId, arxivId, title, abstract, authors, comment, venue, tldr, citationCount)
      positive' <- positive
      pure
        Candidate
          { topicId,
            paper,
            similarity = Similarity {positive = positive', negative},
            verdict = verdict >>= parsePolarity
          }

savedPapers :: Session [(Text, StoredPaper)]
savedPapers = do
  rows <-
    Session.statement
      ()
      [vectorStatement|
        select t.name :: text,
               p.id :: int8, p.arxiv_id :: text, p.title :: text, p.abstract :: text, p.authors :: text[],
               p.comment :: text?, p.venue :: text?, p.tldr :: text?, p.citation_count :: int4?
        from topic_seeds s
        join topics t on t.id = s.topic_id
        join papers p on p.id = s.paper_id
        where s.polarity = 'positive'
          and exists (select 1 from paper_actions a where a.paper_id = s.paper_id and a.topic_id = s.topic_id and a.action = 'saved')
        order by s.created_at desc
      |]
  pure
    [ (topic, paper)
    | (topic, paperId, arxivId, title, abstract, authors, comment, venue, tldr, citationCount) <- toList rows,
      Just paper <- [storedPaper (paperId, arxivId, title, abstract, authors, comment, venue, tldr, citationCount)]
    ]

storedPaper :: (Int64, Text, Text, Text, Vector Text, Maybe Text, Maybe Text, Maybe Text, Maybe Int32) -> Maybe StoredPaper
storedPaper (paperId, rawArxivId, title, abstract, authors, comment, venue, tldr, citationCount) = do
  arxivId <- parseArxivId rawArxivId
  pure StoredPaper {paperId, arxivId, title, abstract, authors = toList authors, comment, venue, tldr, citationCount}

vectorLiteral :: [Float] -> Text
vectorLiteral values = "[" <> Text.intercalate "," (map (Text.pack . show) values) <> "]"
