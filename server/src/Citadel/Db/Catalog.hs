{-# LANGUAGE QuasiQuotes #-}

-- A sync goes on from the start of the oldest transaction still running, since changes are
-- stamped with their transaction's start but only seen once it commits. Whole reads come as
-- rows of arrays, since libpq is read through a foreign call per cell, which for over a
-- hundred thousand rows cost seconds.
module Citadel.Db.Catalog
  ( catalogSince,
    vectorsSince,
    wordMatches,
    fileMatches,
  )
where

import Citadel.Domain.Catalog (CatalogPaper (..), catalogPaper)
import Citadel.Domain.User (UserId (..))
import Citadel.Domain.Vectors (Embedding (..))
import Data.Bits (shiftL, (.|.))
import Data.ByteString (ByteString)
import Data.ByteString qualified as ByteString
import Data.ByteString.Unsafe qualified as ByteString
import Data.Foldable (toList)
import Data.Int (Int64)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Time (UTCTime)
import Data.Vector qualified as Vector
import Data.Vector.Unboxed qualified as Unboxed
import Data.Word (Word32)
import GHC.Float (castWord32ToFloat)
import Hasql.Session (Session)
import Hasql.Session qualified as Session
import Hasql.TH (singletonStatement, vectorStatement)
import Hasql.Transaction (Transaction)
import Hasql.Transaction qualified as Transaction
import Hasql.Transaction.Sessions qualified as Transaction

catalogSince :: Maybe UTCTime -> Session (UTCTime, [CatalogPaper], [Int64])
catalogSince since = do
  mark <- syncPoint
  snapshot $ do
    (ids, published, cited, reputations, venueKeys, importeds, anthologies, proceedingses, s2Venues, titles, authors) <- case since of
      Nothing ->
        Transaction.statement
          ()
          [singletonStatement|
            select coalesce(array_agg(id), '{}') :: int8[], coalesce(array_agg(published_on), '{}') :: date[],
                   coalesce(array_agg(citation_count), '{}') :: int4?[], coalesce(array_agg(author_reputation), '{}') :: float8?[],
                   coalesce(array_agg(venue_key), '{}') :: text?[], coalesce(array_agg(imported), '{}') :: bool[],
                   coalesce(array_agg(acl_id is not null), '{}') :: bool[], coalesce(array_agg(venue), '{}') :: text?[],
                   coalesce(array_agg(s2_venue), '{}') :: text?[],
                   coalesce(array_agg(title), '{}') :: text[], coalesce(array_agg(array_to_string(authors, ' ')), '{}') :: text[]
            from papers
          |]
      Just from ->
        Transaction.statement
          from
          [singletonStatement|
            select coalesce(array_agg(id), '{}') :: int8[], coalesce(array_agg(published_on), '{}') :: date[],
                   coalesce(array_agg(citation_count), '{}') :: int4?[], coalesce(array_agg(author_reputation), '{}') :: float8?[],
                   coalesce(array_agg(venue_key), '{}') :: text?[], coalesce(array_agg(imported), '{}') :: bool[],
                   coalesce(array_agg(acl_id is not null), '{}') :: bool[], coalesce(array_agg(venue), '{}') :: text?[],
                   coalesce(array_agg(s2_venue), '{}') :: text?[],
                   coalesce(array_agg(title), '{}') :: text[], coalesce(array_agg(array_to_string(authors, ' ')), '{}') :: text[]
            from papers where changed_at >= $1 :: timestamptz
          |]
    removed <- maybe (pure []) removedSince since
    let at = (Vector.!)
    pure
      ( mark,
        [ catalogPaper
            CatalogPaper
              { paperId,
                publishedOn = published `at` i,
                citationCount = cited `at` i,
                authorReputation = reputations `at` i,
                venueKey = venueKeys `at` i,
                imported = importeds `at` i,
                inAnthology = anthologies `at` i,
                proceedings = proceedingses `at` i,
                s2Venue = s2Venues `at` i,
                titleWords = titles `at` i,
                authorWords = authors `at` i
              }
        | (i, paperId) <- zip [0 ..] (Vector.toList ids)
        ],
        removed
      )

-- In vector_send's binary form (the dimension, two unused bytes, then big-endian floats), a
-- page at a time, so no array grows past what a query should carry.
vectorsSince :: Maybe UTCTime -> Session (UTCTime, [Embedding], [Int64])
vectorsSince since = do
  mark <- syncPoint
  snapshot $ do
    embeddings <- pages 0
    removed <- maybe (pure []) removedSince since
    pure (mark, embeddings, removed)
  where
    pages after = do
      (ids, models, vectors) <- case since of
        Nothing ->
          Transaction.statement
            after
            [singletonStatement|
              select coalesce(array_agg(paper_id), '{}') :: int8[], coalesce(array_agg(model), '{}') :: text[],
                     coalesce(array_agg(vector_send(embedding)), '{}') :: bytea[]
              from (select paper_id, model, embedding from paper_embeddings where paper_id > $1 :: int8 order by paper_id limit 5000) page
            |]
        Just from ->
          Transaction.statement
            (from, after)
            [singletonStatement|
              select coalesce(array_agg(paper_id), '{}') :: int8[], coalesce(array_agg(model), '{}') :: text[],
                     coalesce(array_agg(vector_send(embedding)), '{}') :: bytea[]
              from (
                select paper_id, model, embedding from paper_embeddings
                where changed_at >= $1 :: timestamptz and paper_id > $2 :: int8 order by paper_id limit 5000
              ) page
            |]
      let page = [Embedding {paperId, model, vector = floats bytes} | (paperId, model, bytes) <- zip3 (Vector.toList ids) (Vector.toList models) (Vector.toList vectors)]
      if Vector.null ids then pure [] else (page <>) <$> pages (Vector.last ids)

floats :: ByteString -> Unboxed.Vector Float
floats bytes = Unboxed.generate ((ByteString.length bytes - 4) `div` 4) (\i -> castWord32ToFloat (word (4 + 4 * i)))
  where
    word o = byte o `shiftL` 24 .|. byte (o + 1) `shiftL` 16 .|. byte (o + 2) `shiftL` 8 .|. byte (o + 3)
    byte :: Int -> Word32
    byte o = fromIntegral (ByteString.unsafeIndex bytes o)

wordMatches :: Text -> Session (Set Int64)
wordMatches query =
  Set.fromList . Vector.toList
    <$> Session.statement
      query
      [singletonStatement|
        select coalesce(array_agg(id), '{}') :: int8[] from papers
        where paper_words(title, abstract, authors) @@ paper_search_query($1 :: text)
      |]

fileMatches :: UserId -> Text -> Session (Set Int64)
fileMatches (UserId userId) query =
  Set.fromList . Vector.toList
    <$> Session.statement
      (userId, query)
      [singletonStatement|
        select coalesce(array_agg(distinct f.paper_id), '{}') :: int8[]
        from paper_files f join file_texts t on t.sha256 = f.sha256
        where f.user_id = $1 :: int8 and f.kind = 'pdf' and not f.deleted and file_words(t.text) @@ paper_search_query($2 :: text)
      |]

snapshot :: Transaction a -> Session a
snapshot = Transaction.transaction Transaction.RepeatableRead Transaction.Read

-- Before the snapshot, so that whatever it doesn't see began at or after this point. Only
-- client sessions write papers; autovacuum and the like would hold the point back for long.
syncPoint :: Session UTCTime
syncPoint =
  Session.statement
    ()
    [singletonStatement|
      select least(now(), (
        select min(xact_start) from pg_stat_activity
        where datname = current_database() and backend_type = 'client backend'
      )) :: timestamptz
    |]

removedSince :: UTCTime -> Transaction [Int64]
removedSince since = toList <$> Transaction.statement since [vectorStatement| select paper_id :: int8 from removed_papers where removed_at >= $1 :: timestamptz |]
