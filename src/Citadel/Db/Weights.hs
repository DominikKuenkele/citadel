{-# LANGUAGE QuasiQuotes #-}

module Citadel.Db.Weights (loadWeights, saveWeights) where

import Citadel.Domain.Scoring (Weights (..))
import Data.Foldable (toList)
import Data.Maybe (fromMaybe)
import Data.Vector qualified as Vector
import Hasql.Session (Session)
import Hasql.Session qualified as Session
import Hasql.TH (resultlessStatement, vectorStatement)

loadWeights :: Session Weights
loadWeights = do
  rows <- toList <$> Session.statement () [vectorStatement| select component :: text, weight :: float8 from score_weights |]
  let weightOf name = fromMaybe 0 (lookup name rows)
  pure Weights {topic = weightOf "topic", recency = weightOf "recency", citations = weightOf "citations", authors = weightOf "authors"}

saveWeights :: Weights -> Session ()
saveWeights weights =
  Session.statement
    (Vector.fromList ["topic", "recency", "citations", "authors"], Vector.fromList [weights.topic, weights.recency, weights.citations, weights.authors])
    [resultlessStatement|
      insert into score_weights (component, weight)
      select * from unnest($1 :: text[], $2 :: float8[])
      on conflict (component) do update set weight = excluded.weight
    |]
