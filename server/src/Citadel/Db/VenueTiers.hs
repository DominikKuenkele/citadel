{-# LANGUAGE QuasiQuotes #-}

module Citadel.Db.VenueTiers (TierRow (..), SourceVenue (..), aliasesOf, ratedVenues, isVenue, isAnthologyVenue, setTier) where

import Citadel.Domain.Venue (Tier, parseTier, tierText)
import Data.Foldable (toList)
import Data.Int (Int64)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Vector qualified as Vector
import Hasql.Session (Session)
import Hasql.Session qualified as Session
import Hasql.TH (resultlessStatement, singletonStatement, vectorStatement)

data TierRow = TierRow
  { venue :: Text,
    example :: Maybe Text,
    papers :: Int64,
    inAnthology :: Bool,
    tier :: Maybe Tier,
    aliases :: [SourceVenue]
  }

data SourceVenue = SourceVenue
  { source :: Text,
    sourceId :: Text,
    name :: Text,
    manual :: Bool
  }

ratedVenues :: Session (Map.Map Text Tier)
ratedVenues = do
  rows <- Session.statement () [vectorStatement| select venue :: text, tier :: text from venue_tiers |]
  pure (Map.fromList [(venue, tier) | (venue, raw) <- toList rows, Just tier <- [parseTier raw]])

-- The names other sources give the venues, an OpenAlex source by its venue's name.
aliasesOf :: [Text] -> Session (Map.Map Text [SourceVenue])
aliasesOf venues = do
  rows <-
    Session.statement
      (Vector.fromList venues)
      [vectorStatement|
        select a.venue :: text, a.source :: text, a.source_id :: text,
               case when a.source = 'openalex'
                 then coalesce((select min(oa_venue) from papers p where p.oa_source_id = a.source_id), a.source_id)
                 else a.source_id end :: text,
               a.manual :: bool
        from venue_aliases a where a.venue = any ($1 :: text[])
        order by a.manual desc, a.papers desc
      |]
  pure (Map.fromListWith (flip (<>)) [(venue, [SourceVenue {source, sourceId, name, manual}]) | (venue, source, sourceId, name, manual) <- toList rows])

isVenue :: Text -> Session Bool
isVenue venue =
  Session.statement
    venue
    [singletonStatement|
      select (exists (select from papers where venue_key = $1 :: text) or exists (select from venue_tiers where venue = $1 :: text)) :: bool
    |]

isAnthologyVenue :: Text -> Session Bool
isAnthologyVenue venue =
  Session.statement
    venue
    [singletonStatement| select exists (select from papers where venue_key = $1 :: text and acl_id is not null) :: bool |]

setTier :: Text -> Maybe Tier -> Session ()
setTier venue = \case
  Nothing -> Session.statement venue [resultlessStatement| delete from venue_tiers where venue = $1 :: text |]
  Just tier ->
    Session.statement
      (venue, tierText tier)
      [resultlessStatement|
        insert into venue_tiers (venue, tier) values ($1 :: text, $2 :: text)
        on conflict (venue) do update set tier = excluded.tier
      |]
