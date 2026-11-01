{-# LANGUAGE QuasiQuotes #-}

module Citadel.Db.Papers
  ( Stats (..),
    stats,
    insertPapers,
    paperIdByArxivId,
    countUnenriched,
    unenrichedAfter,
    saveEnrichments,
    countDueForRefresh,
    dueForRefresh,
    saveCitations,
    signals,
    papersByIds,
  )
where

import Citadel.Domain.AclId (parseAclId)
import Citadel.Domain.ArxivId (ArxivId, arxivIdText, parseArxivId)
import Citadel.Domain.Paper (ArxivPaper (..), Citations (..), Enrichment (..), PaperIds (..), StoredPaper (..), weightedHIndex)
import Citadel.Domain.Scoring (Signals (..), Similarity (..))
import Citadel.Domain.Topic (parsePolarity)
import Data.Foldable (toList)
import Data.Int (Int32, Int64)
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
countUnenriched :: Session Int64
countUnenriched =
  Session.statement () [singletonStatement| select count(*) :: int8 from papers where enriched_at is null |]

unenrichedAfter :: Int64 -> Int32 -> Session [(Int64, PaperIds)]
unenrichedAfter after limit = do
  rows <-
    Session.statement
      (after, limit)
      [vectorStatement|
        select id :: int8, arxiv_id :: text?, acl_id :: text?, s2_corpus_id :: int8? from papers
        where enriched_at is null and id > $1 :: int8
        order by id limit $2 :: int4
      |]
  pure [(paperId, paperIds arxivId aclId corpusId) | (paperId, arxivId, aclId, corpusId) <- toList rows]

-- Ranking needs the embedding, so a paper without one stays pending and is looked up again.
saveEnrichments :: [(Int64, Enrichment)] -> Session ()
saveEnrichments batch =
  Session.statement
    ( Vector.fromList (map fst batch),
      Vector.fromList (map ((.corpusId) . snd) batch),
      Vector.fromList (map ((.tldr) . snd) batch),
      Vector.fromList (map ((.venue) . snd) batch),
      Vector.fromList (map ((.citationCount) . snd) batch),
      Vector.fromList (map (fmap vectorLiteral . (.embedding) . snd) batch),
      Vector.fromList (map (intArrayLiteral . (.authorHIndexes) . snd) batch),
      Vector.fromList (map (weightedHIndex . (.authorHIndexes) . snd) batch)
    )
    [resultlessStatement|
      update papers
      set s2_corpus_id = batch.corpus_id,
          tldr = batch.tldr,
          venue = batch.venue,
          citation_count = batch.citation_count,
          embedding = batch.embedding :: vector,
          author_h_indexes = batch.author_h_indexes :: int4[],
          author_reputation = batch.author_reputation,
          enriched_at = case when batch.embedding is null then null else now() end
      from unnest($1 :: int8[], $2 :: int8[], $3 :: text?[], $4 :: text?[], $5 :: int4[], $6 :: text?[], $7 :: text[], $8 :: float8[])
        as batch (id, corpus_id, tldr, venue, citation_count, embedding, author_h_indexes, author_reputation)
      where papers.id = batch.id
    |]

countDueForRefresh :: Session Int64
countDueForRefresh =
  Session.statement
    ()
    [singletonStatement|
      select count(*) :: int8 from papers
      where enriched_at is not null and coalesce(refreshed_at, enriched_at) < now() - interval '1 day'
    |]

dueForRefresh :: Int64 -> Int32 -> Session [(Int64, PaperIds)]
dueForRefresh after limit = do
  rows <-
    Session.statement
      (after, limit)
      [vectorStatement|
        select id :: int8, arxiv_id :: text?, acl_id :: text?, s2_corpus_id :: int8? from papers
        where enriched_at is not null
          and coalesce(refreshed_at, enriched_at) < now() - interval '1 day'
          and id > $1 :: int8
        order by id limit $2 :: int4
      |]
  pure [(paperId, paperIds arxivId aclId corpusId) | (paperId, arxivId, aclId, corpusId) <- toList rows]

-- Papers S2 no longer returns keep their values but still count as refreshed, so
-- they aren't asked for again on every run.
saveCitations :: [(Int64, Maybe Citations)] -> Session ()
saveCitations batch =
  Session.statement
    ( Vector.fromList (map fst batch),
      Vector.fromList (map (fmap (.citationCount) . snd) batch),
      Vector.fromList (map ((>>= (.venue)) . snd) batch),
      Vector.fromList (map (fmap (intArrayLiteral . (.authorHIndexes)) . snd) batch),
      Vector.fromList (map (fmap (weightedHIndex . (.authorHIndexes)) . snd) batch)
    )
    [resultlessStatement|
      update papers
      set citation_count = coalesce(batch.citation_count, papers.citation_count),
          venue = coalesce(batch.venue, papers.venue),
          author_h_indexes = coalesce(batch.author_h_indexes :: int4[], papers.author_h_indexes),
          author_reputation = coalesce(batch.author_reputation, papers.author_reputation),
          refreshed_at = now()
      from unnest($1 :: int8[], $2 :: int4?[], $3 :: text?[], $4 :: text?[], $5 :: float8?[])
        as batch (id, citation_count, venue, author_h_indexes, author_reputation)
      where papers.id = batch.id
    |]

-- Signals are loaded for every paper: scores are scaled against the whole collection,
-- and filtering, sorting and paging happen in Haskell; details are fetched for the
-- visible page only. The topic's seeds are materialized once and compared per paper,
-- because joining them per row looked each seed up again for every paper. A paper is
-- never compared with itself, so making it a seed doesn't inflate its own score.
signals :: Maybe Int64 -> Maybe Text -> Session [Signals]
signals topicId search = do
  rows <-
    Session.statement
      (topicId, search)
      [vectorStatement|
        with seeds as materialized (
          select seed.id, s.polarity, seed.embedding
          from topic_seeds s join papers seed on seed.id = s.paper_id
          where s.topic_id = $1 :: int8? and seed.embedding is not null
        )
        select p.id :: int8, p.published_on :: date, p.citation_count :: int4?, p.author_reputation :: float8?,
               sims.positive :: float8?, sims.negative :: float8?,
               (select seeds.polarity from seeds where seeds.id = p.id) :: text?,
               exists (select 1 from reading_list r where r.paper_id = p.id) :: bool,
               (case when p.search @@ paper_search_query($2 :: text?) then ts_rank_cd(p.search, paper_search_query($2 :: text?)) end) :: float4?
        from papers p
        left join lateral (
          select max(1 - (p.embedding <=> seeds.embedding)) filter (where seeds.polarity = 'positive') as positive,
                 max(1 - (p.embedding <=> seeds.embedding)) filter (where seeds.polarity = 'negative') as negative
          from seeds where seeds.id <> p.id
        ) sims on true
      |]
  pure
    [ Signals
        { paperId,
          publishedOn,
          citationCount,
          authorReputation,
          similarity = (\pos -> Similarity {positive = pos, negative}) <$> positive,
          verdict = verdict >>= parsePolarity,
          onReadingList,
          textRank = realToFrac <$> textRank
        }
    | (paperId, publishedOn, citationCount, authorReputation, positive, negative, verdict, onReadingList, textRank) <- toList rows
    ]

papersByIds :: [Int64] -> Session [StoredPaper]
papersByIds ids = do
  rows <-
    Session.statement
      (Vector.fromList ids)
      [vectorStatement|
        select p.id :: int8, p.arxiv_id :: text?, p.acl_id :: text?, p.s2_corpus_id :: int8?,
               p.title :: text, p.abstract :: text, p.authors :: text[],
               p.comment :: text?, p.venue :: text?, p.tldr :: text?, p.citation_count :: int4?, p.published_on :: date,
               coalesce(p.author_h_indexes, '{}') :: int4?[]
        from papers p where p.id = any ($1 :: int8[])
      |]
  pure (map storedPaper (toList rows))

storedPaper :: (Int64, Maybe Text, Maybe Text, Maybe Int64, Text, Text, Vector Text, Maybe Text, Maybe Text, Maybe Text, Maybe Int32, Day, Vector (Maybe Int32)) -> StoredPaper
storedPaper (paperId, arxivId, aclId, corpusId, title, abstract, authors, comment, venue, tldr, citationCount, publishedOn, hIndexes) =
  StoredPaper {paperId, ids = paperIds arxivId aclId corpusId, title, abstract, authors = toList authors, comment, venue, tldr, citationCount, publishedOn, authorHIndexes = toList hIndexes}

paperIds :: Maybe Text -> Maybe Text -> Maybe Int64 -> PaperIds
paperIds arxivId aclId corpusId = PaperIds {arxivId = arxivId >>= parseArxivId, aclId = aclId >>= parseAclId, corpusId}

intArrayLiteral :: [Maybe Int32] -> Text
intArrayLiteral values = "{" <> Text.intercalate "," (map (maybe "NULL" (Text.pack . show)) values) <> "}"

vectorLiteral :: [Float] -> Text
vectorLiteral values = "[" <> Text.intercalate "," (map (Text.pack . show) values) <> "]"
