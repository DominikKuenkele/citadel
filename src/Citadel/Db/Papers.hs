{-# LANGUAGE QuasiQuotes #-}

module Citadel.Db.Papers
  ( Stats (..),
    stats,
    insertPapers,
    paperIdByArxivId,
    unenrichedAfter,
    saveEnrichments,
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
import Hasql.TH (maybeStatement, resultlessStatement, rowsAffectedStatement, singletonStatement, vectorStatement)

data Stats = Stats
  { papers :: Int64,
    pendingEnrichment :: Int64,
    withEmbedding :: Int64,
    latestPublication :: Maybe Day
  }

stats :: Session Stats
stats = do
  (papers, pendingEnrichment, withEmbedding, latestPublication) <-
    Session.statement
      ()
      [singletonStatement|
        select count(*) :: int8,
               count(*) filter (where enriched_at is null) :: int8,
               count(embedding) :: int8,
               max(published_on) :: date?
        from papers
      |]
  pure Stats {papers, pendingEnrichment, withEmbedding, latestPublication}

-- One statement per batch keeps a full backfill at a few hundred round trips.
-- Author lists travel as one string per paper because arrays of arrays can't be unnested.
insertPapers :: [ArxivPaper] -> Session Int64
insertPapers batch =
  Session.statement
    ( Vector.fromList (map (arxivIdText . (.arxivId)) batch),
      Vector.fromList (map (.title) batch),
      Vector.fromList (map (.abstract) batch),
      Vector.fromList (map (Text.intercalate authorSeparator . (.authors)) batch),
      Vector.fromList (map (.comment) batch),
      Vector.fromList (map (.publishedOn) batch)
    )
    [rowsAffectedStatement|
      insert into papers (arxiv_id, title, abstract, authors, comment, published_on)
      select arxiv_id, title, abstract, string_to_array(authors, chr(31)), comment, published_on
      from unnest($1 :: text[], $2 :: text[], $3 :: text[], $4 :: text[], $5 :: text?[], $6 :: date[])
        as batch (arxiv_id, title, abstract, authors, comment, published_on)
      on conflict (arxiv_id) do nothing
    |]

authorSeparator :: Text
authorSeparator = Text.singleton '\x1f'

paperIdByArxivId :: ArxivId -> Session (Maybe Int64)
paperIdByArxivId arxivId =
  Session.statement
    (arxivIdText arxivId)
    [maybeStatement| select id :: int8 from papers where arxiv_id = $1 :: text |]

-- Paging by id instead of always taking the first pending papers keeps papers S2
-- doesn't know from blocking everything behind them.
unenrichedAfter :: Int64 -> Int32 -> Session [(Int64, ArxivId)]
unenrichedAfter after limit = do
  rows <-
    Session.statement
      (after, limit)
      [vectorStatement|
        select id :: int8, arxiv_id :: text from papers
        where enriched_at is null and id > $1 :: int8
        order by id limit $2 :: int4
      |]
  pure [(paperId, arxivId) | (paperId, raw) <- toList rows, Just arxivId <- [parseArxivId raw]]

-- Ranking needs the embedding, so a paper without one stays pending and is looked up again.
saveEnrichments :: [(ArxivId, Enrichment)] -> Session ()
saveEnrichments batch =
  Session.statement
    ( Vector.fromList (map (arxivIdText . fst) batch),
      Vector.fromList (map ((.corpusId) . snd) batch),
      Vector.fromList (map ((.tldr) . snd) batch),
      Vector.fromList (map ((.venue) . snd) batch),
      Vector.fromList (map ((.citationCount) . snd) batch),
      Vector.fromList (map (fmap vectorLiteral . (.embedding) . snd) batch)
    )
    [resultlessStatement|
      update papers
      set s2_corpus_id = batch.corpus_id,
          tldr = batch.tldr,
          venue = batch.venue,
          citation_count = batch.citation_count,
          embedding = batch.embedding :: vector,
          enriched_at = case when batch.embedding is null then null else now() end
      from unnest($1 :: text[], $2 :: int8[], $3 :: text?[], $4 :: text?[], $5 :: int4[], $6 :: text?[])
        as batch (arxiv_id, corpus_id, tldr, venue, citation_count, embedding)
      where papers.arxiv_id = batch.arxiv_id
    |]

-- A paper is never compared with itself, so saving it doesn't inflate its own score.
candidates :: Day -> Day -> Session [Candidate]
candidates from to = do
  rows <-
    Session.statement
      (from, to)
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
        where p.published_on between $1 :: date and $2 :: date and p.embedding is not null and seed.embedding is not null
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
