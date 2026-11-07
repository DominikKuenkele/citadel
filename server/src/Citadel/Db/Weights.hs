{-# LANGUAGE QuasiQuotes #-}

module Citadel.Db.Weights (loadWeights, saveWeights) where

import Citadel.Domain.Scoring (Weights (..), defaultWeights)
import Citadel.Domain.User (UserId (..))
import Data.Foldable (toList)
import Data.Maybe (fromMaybe)
import Data.Vector qualified as Vector
import Hasql.Session (Session)
import Hasql.Session qualified as Session
import Hasql.TH (resultlessStatement, vectorStatement)

loadWeights :: UserId -> Session Weights
loadWeights (UserId userId) = do
  rows <-
    toList
      <$> Session.statement
        userId
        [vectorStatement| select component :: text, weight :: float8 from score_weights where user_id = $1 :: int8 |]
  let weightOf name fallback = fromMaybe (fallback defaultWeights) (lookup name rows)
  pure
    Weights
      { topic = weightOf "topic" (.topic),
        recency = weightOf "recency" (.recency),
        citations = weightOf "citations" (.citations),
        authors = weightOf "authors" (.authors),
        venue = weightOf "venue" (.venue)
      }

saveWeights :: UserId -> Weights -> Session ()
saveWeights (UserId userId) weights =
  Session.statement
    (userId, Vector.fromList ["topic", "recency", "citations", "authors", "venue"], Vector.fromList [weights.topic, weights.recency, weights.citations, weights.authors, weights.venue])
    [resultlessStatement|
      insert into score_weights (user_id, component, weight)
      select $1 :: int8, component, weight from unnest($2 :: text[], $3 :: float8[]) as w (component, weight)
      on conflict (user_id, component) do update set weight = excluded.weight
    |]
