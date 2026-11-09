{-# LANGUAGE QuasiQuotes #-}

module Citadel.Db.Topics
  ( listTopics,
    createTopic,
    listSeeds,
    setSeed,
    deleteSeed,
  )
where

import Citadel.Domain.AclId (parseAclId)
import Citadel.Domain.ArxivId (parseArxivId)
import Citadel.Domain.Paper (PaperIds (..))
import Citadel.Domain.Topic (Polarity (..), Seed (..), Topic (..), parsePolarity, polarityText)
import Citadel.Domain.User (UserId (..))
import Data.Foldable (toList)
import Data.Int (Int64)
import Data.Text (Text)
import Hasql.Session (Session)
import Hasql.Session qualified as Session
import Hasql.TH (resultlessStatement, vectorStatement)
import Hasql.Transaction (Transaction)
import Hasql.Transaction qualified as Transaction

listTopics :: UserId -> Session [Topic]
listTopics (UserId userId) = do
  rows <- Session.statement userId [vectorStatement| select id :: int8, name :: text from topics where user_id = $1 :: int8 order by name |]
  pure [Topic {topicId, name} | (topicId, name) <- toList rows]

createTopic :: UserId -> Text -> Session ()
createTopic (UserId userId) name =
  Session.statement
    (userId, name)
    [resultlessStatement| insert into topics (user_id, name) values ($1 :: int8, $2 :: text) on conflict (user_id, name) do nothing |]

listSeeds :: UserId -> Session [Seed]
listSeeds (UserId userId) = do
  rows <-
    Session.statement
      userId
      [vectorStatement|
        select s.topic_id :: int8, p.id :: int8, p.arxiv_id :: text?, p.acl_id :: text?, p.s2_corpus_id :: int8?,
               p.title :: text, s.polarity :: text,
               exists (select from paper_embeddings e where e.paper_id = p.id) :: bool
        from topic_seeds s
        join topics t on t.id = s.topic_id
        join papers p on p.id = s.paper_id
        where t.user_id = $1 :: int8
        order by s.created_at desc
      |]
  pure
    [ Seed {topicId, paperId, ids = PaperIds {arxivId = arxivId >>= parseArxivId, aclId = aclId >>= parseAclId, corpusId}, title, polarity, hasEmbedding}
    | (topicId, paperId, arxivId, aclId, corpusId, title, rawPolarity, hasEmbedding) <- toList rows,
      Just polarity <- [parsePolarity rawPolarity]
    ]

-- Topic ids come from URLs, so every change checks that the topic is the user's.
setSeed :: UserId -> Int64 -> Int64 -> Polarity -> Transaction ()
setSeed (UserId userId) topicId paperId polarity =
  Transaction.statement
    (userId, topicId, paperId, polarityText polarity)
    [resultlessStatement|
      insert into topic_seeds (topic_id, paper_id, polarity)
      select id, $3 :: int8, $4 :: text from topics where id = $2 :: int8 and user_id = $1 :: int8
      on conflict (topic_id, paper_id) do update set polarity = excluded.polarity
    |]

deleteSeed :: UserId -> Int64 -> Int64 -> Transaction ()
deleteSeed (UserId userId) topicId paperId =
  Transaction.statement
    (userId, topicId, paperId)
    [resultlessStatement|
      delete from topic_seeds s using topics t
      where s.topic_id = t.id and t.user_id = $1 :: int8 and s.topic_id = $2 :: int8 and s.paper_id = $3 :: int8
    |]
