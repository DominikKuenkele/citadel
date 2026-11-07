{-# LANGUAGE QuasiQuotes #-}

module Citadel.Db.Venues
  ( VenueRow (..),
    overview,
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

-- A venue as listed in Settings: how many stored papers Semantic Scholar places there,
-- how many of those came through the Anthology anyway, and whether it is harvested.
data VenueRow = VenueRow
  { name :: Text,
    papers :: Int64,
    viaAnthology :: Int64,
    included :: Bool,
    harvestedAt :: Maybe UTCTime
  }

overview :: Session [VenueRow]
overview = do
  rows <-
    Session.statement
      ()
      [vectorStatement|
        with counts as (
          select s2_venue as name, count(*) as papers, count(*) filter (where acl_id is not null) as via_anthology
          from papers where s2_venue is not null group by s2_venue
        )
        select coalesce(v.name, c.name) :: text, coalesce(c.papers, 0) :: int8, coalesce(c.via_anthology, 0) :: int8,
               (v.name is not null) :: bool, v.harvested_at :: timestamptz?
        from counts c full outer join venues v on v.name = c.name
        order by (v.name is not null) desc, coalesce(c.papers, 0) desc
        limit 100
      |]
  pure [VenueRow {name, papers, viaAnthology, included, harvestedAt} | (name, papers, viaAnthology, included, harvestedAt) <- toList rows]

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

-- Venues not harvested within the last day, with their search name and whether
-- all their years were imported already.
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

-- The corpus id of one stored paper at the venue, to look up the venue's other names.
samplePaper :: Text -> Session (Maybe Int64)
samplePaper name =
  Session.statement
    name
    [maybeStatement| select s2_corpus_id :: int8 from papers where s2_venue = $1 :: text and s2_corpus_id is not null limit 1 |]
