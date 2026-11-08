{-# LANGUAGE QuasiQuotes #-}

module Citadel.Db.Runs (ping, Run (..), record, lastRuns) where

import Control.Monad (void)
import Data.Foldable (toList)
import Data.Text (Text)
import Data.Time (UTCTime)
import Hasql.Session (Session)
import Hasql.Session qualified as Session
import Hasql.TH (resultlessStatement, singletonStatement, vectorStatement)

data Run = Run
  { stage :: Text,
    finishedAt :: UTCTime,
    failure :: Maybe Text
  }

record :: Text -> Maybe Text -> Session ()
record stage failure =
  Session.statement
    (stage, failure)
    [resultlessStatement|
      insert into pipeline_runs (stage, finished_at, error) values ($1 :: text, now(), $2 :: text?)
      on conflict (stage) do update set finished_at = excluded.finished_at, error = excluded.error
    |]

lastRuns :: Session [Run]
lastRuns = do
  rows <- Session.statement () [vectorStatement| select stage :: text, finished_at :: timestamptz, error :: text? from pipeline_runs |]
  pure [Run {stage, finishedAt, failure} | (stage, finishedAt, failure) <- toList rows]

ping :: Session ()
ping = void (Session.statement () [singletonStatement| select 1 :: int4 |])
