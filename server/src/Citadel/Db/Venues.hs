{-# LANGUAGE QuasiQuotes #-}

module Citadel.Db.Venues
  ( VenueRow (..),
    harvested,
    include,
    exclude,
    due,
    markHarvested,
    samplePaper,
  )
where

import Data.Foldable (toList)
import Data.Int (Int64)
import Data.Text (Text)
import Data.Time (UTCTime)
import Hasql.Session (Session)
import Hasql.Session qualified as Session
import Hasql.TH (maybeStatement, resultlessStatement, vectorStatement)

data VenueRow = VenueRow
  { name :: Text,
    papers :: Int64,
    viaAnthology :: Int64,
    included :: Bool,
    harvestedAt :: Maybe UTCTime
  }

-- The venues included for harvesting, with when each was harvested last.
harvested :: Session [(Text, Maybe UTCTime)]
harvested = toList <$> Session.statement () [vectorStatement| select name :: text, harvested_at :: timestamptz? from venues |]

include :: Text -> Text -> Session ()
include name query =
  Session.statement
    (name, query)
    [resultlessStatement|
      insert into venues (name, query) values ($1 :: text, $2 :: text)
      on conflict (name) do update set query = excluded.query
    |]

exclude :: Text -> Session ()
exclude name =
  Session.statement name [resultlessStatement| delete from venues where name = $1 :: text |]

due :: Session [(Text, Text, Bool)]
due =
  toList
    <$> Session.statement
      ()
      [vectorStatement|
        select name :: text, query :: text, backfilled :: bool from venues
        where harvested_at is null or harvested_at < now() - interval '1 day'
        order by name
      |]

markHarvested :: Text -> Session ()
markHarvested name =
  Session.statement
    name
    [resultlessStatement| update venues set backfilled = true, harvested_at = now() where name = $1 :: text |]

samplePaper :: Text -> Session (Maybe Int64)
samplePaper name =
  Session.statement
    name
    [maybeStatement| select s2_corpus_id :: int8 from papers where s2_venue = $1 :: text and s2_corpus_id is not null limit 1 |]
