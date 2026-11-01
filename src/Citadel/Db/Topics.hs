{-# LANGUAGE QuasiQuotes #-}

module Citadel.Db.Topics
  ( listTopics,
    createTopic,
    listSeeds,
    upsertSeed,
    deleteSeed,
    recordVerdict,
  )
where

import Citadel.Domain.Topic (Polarity (..), Seed (..), Topic (..), parsePolarity, polarityText)
import Data.Foldable (toList)
import Data.Int (Int64)
import Data.Text (Text)
import Hasql.Session (Session)
import Hasql.Session qualified as Session
import Hasql.TH (resultlessStatement, vectorStatement)

listTopics :: Session [Topic]
listTopics = do
  rows <- Session.statement () [vectorStatement| select id :: int8, name :: text from topics order by name |]
  pure [Topic {topicId, name} | (topicId, name) <- toList rows]

createTopic :: Text -> Session ()
createTopic name =
  Session.statement
    name
    [resultlessStatement| insert into topics (name) values ($1 :: text) on conflict (name) do nothing |]

listSeeds :: Session [Seed]
listSeeds = do
  rows <-
    Session.statement
      ()
      [vectorStatement|
        select s.topic_id :: int8, p.id :: int8, p.arxiv_id :: text, p.title :: text, s.polarity :: text,
               (p.embedding is not null) :: bool
        from topic_seeds s join papers p on p.id = s.paper_id
        order by s.created_at desc
      |]
  pure
    [ Seed {topicId, paperId, arxivId, title, polarity, hasEmbedding}
    | (topicId, paperId, arxivId, title, rawPolarity, hasEmbedding) <- toList rows,
      Just polarity <- [parsePolarity rawPolarity]
    ]

upsertSeed :: Int64 -> Int64 -> Polarity -> Session ()
upsertSeed topicId paperId polarity =
  Session.statement
    (topicId, paperId, polarityText polarity)
    [resultlessStatement|
      insert into topic_seeds (topic_id, paper_id, polarity) values ($1 :: int8, $2 :: int8, $3 :: text)
      on conflict (topic_id, paper_id) do update set polarity = excluded.polarity
    |]

deleteSeed :: Int64 -> Int64 -> Session ()
deleteSeed topicId paperId =
  Session.statement
    (topicId, paperId)
    [resultlessStatement| delete from topic_seeds where topic_id = $1 :: int8 and paper_id = $2 :: int8 |]

recordVerdict :: Int64 -> Int64 -> Polarity -> Session ()
recordVerdict topicId paperId polarity = do
  upsertSeed topicId paperId polarity
  Session.statement
    (paperId, topicId, action polarity)
    [resultlessStatement|
      insert into paper_actions (paper_id, topic_id, action) values ($1 :: int8, $2 :: int8, $3 :: text)
    |]
  where
    action Positive = "saved" :: Text
    action Negative = "dismissed"
