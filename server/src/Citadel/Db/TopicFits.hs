{-# LANGUAGE QuasiQuotes #-}

-- Kept rather than computed per request, since comparing every paper with every seed took
-- seconds. A paper is never compared with itself, so making it a seed doesn't inflate its own
-- score, and only with seeds embedded by the same model, since vectors of different models
-- don't compare.
--
-- Each runs in the transaction of the change it follows, so fits can't fall behind their
-- seeds or vectors. The topics are locked first: two refits of one topic, each deleting
-- before inserting, would otherwise insert the same rows.
module Citadel.Db.TopicFits
  ( refitTopics,
    refitTopicsSeededBy,
    fitPapers,
    fitsChangedAt,
    topicFits,
  )
where

import Citadel.Domain.User (UserId (..))
import Data.Foldable (toList)
import Data.Int (Int64)
import Data.Time (UTCTime)
import Data.Vector qualified as Vector
import Hasql.Session (Session)
import Hasql.Session qualified as Session
import Hasql.TH (maybeStatement, resultlessStatement, singletonStatement, vectorStatement)
import Hasql.Transaction (Transaction)
import Hasql.Transaction qualified as Transaction
import Hasql.Transaction.Sessions qualified as Transaction

refitTopics :: [Int64] -> Transaction ()
refitTopics [] = pure ()
refitTopics topicIds = do
  _ <- Transaction.statement ids [vectorStatement| select id :: int8 from topics where id = any ($1 :: int8[]) order by id for no key update |]
  Transaction.statement ids [resultlessStatement| delete from topic_fits where topic_id = any ($1 :: int8[]) |]
  Transaction.statement
    ids
    [resultlessStatement|
      with seeds as materialized (
        select s.topic_id, e.paper_id as id, s.polarity, e.embedding, e.model
        from topic_seeds s join paper_embeddings e on e.paper_id = s.paper_id
        where s.topic_id = any ($1 :: int8[])
      )
      insert into topic_fits (topic_id, paper_id, positive, negative)
      select t.topic_id, e.paper_id, sims.positive, sims.negative
      from (select distinct topic_id from seeds) t
      cross join paper_embeddings e
      cross join lateral (
        select max(1 - (e.embedding <=> seeds.embedding)) filter (where seeds.polarity = 'positive') as positive,
               max(1 - (e.embedding <=> seeds.embedding)) filter (where seeds.polarity = 'negative') as negative
        from seeds where seeds.topic_id = t.topic_id and seeds.id <> e.paper_id and seeds.model = e.model
      ) sims
      where sims.positive is not null
    |]
  where
    ids = Vector.fromList topicIds

refitTopicsSeededBy :: [Int64] -> Transaction ()
refitTopicsSeededBy [] = pure ()
refitTopicsSeededBy paperIds =
  refitTopics . toList
    =<< Transaction.statement
      (Vector.fromList paperIds)
      [vectorStatement| select distinct topic_id :: int8 from topic_seeds where paper_id = any ($1 :: int8[]) |]

fitPapers :: [Int64] -> Transaction ()
fitPapers [] = pure ()
fitPapers paperIds = do
  _ <- Transaction.statement () [vectorStatement| select id :: int8 from topics where id in (select topic_id from topic_seeds) order by id for no key update |]
  Transaction.statement ids [resultlessStatement| delete from topic_fits where paper_id = any ($1 :: int8[]) |]
  Transaction.statement
    ids
    [resultlessStatement|
      with seeds as materialized (
        select s.topic_id, e.paper_id as id, s.polarity, e.embedding, e.model
        from topic_seeds s join paper_embeddings e on e.paper_id = s.paper_id
      )
      insert into topic_fits (topic_id, paper_id, positive, negative)
      select t.topic_id, e.paper_id, sims.positive, sims.negative
      from (select distinct topic_id from seeds) t
      cross join paper_embeddings e
      cross join lateral (
        select max(1 - (e.embedding <=> seeds.embedding)) filter (where seeds.polarity = 'positive') as positive,
               max(1 - (e.embedding <=> seeds.embedding)) filter (where seeds.polarity = 'negative') as negative
        from seeds where seeds.topic_id = t.topic_id and seeds.id <> e.paper_id and seeds.model = e.model
      ) sims
      where e.paper_id = any ($1 :: int8[]) and sims.positive is not null
    |]
  where
    ids = Vector.fromList paperIds

fitsChangedAt :: UserId -> Int64 -> Session (Maybe UTCTime)
fitsChangedAt (UserId userId) topicId =
  Session.statement
    (userId, topicId)
    [maybeStatement| select fits_changed_at :: timestamptz from topics where id = $2 :: int8 and user_id = $1 :: int8 |]

topicFits :: Int64 -> Session (Maybe (UTCTime, [(Int64, Double, Maybe Double)]))
topicFits topicId = Transaction.transaction Transaction.RepeatableRead Transaction.Read $ do
  changedAt <- Transaction.statement topicId [maybeStatement| select fits_changed_at :: timestamptz from topics where id = $1 :: int8 |]
  (ids, positives, negatives) <-
    Transaction.statement
      topicId
      [singletonStatement|
        select coalesce(array_agg(paper_id), '{}') :: int8[], coalesce(array_agg(positive), '{}') :: float8[],
               coalesce(array_agg(negative), '{}') :: float8?[]
        from topic_fits where topic_id = $1 :: int8
      |]
  pure ((\at -> (at, zip3 (Vector.toList ids) (Vector.toList positives) (Vector.toList negatives))) <$> changedAt)
