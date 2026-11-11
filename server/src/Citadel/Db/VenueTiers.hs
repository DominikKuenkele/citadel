{-# LANGUAGE QuasiQuotes #-}

module Citadel.Db.VenueTiers (TierRow (..), SourceVenue (..), tierRows, ratedVenues, venuesMatching, mergeTargets, isVenue, isAnthologyVenue, setTier) where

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

tierRows :: Maybe Text -> Session [TierRow]
tierRows search = do
  rows <-
    Session.statement
      search
      [vectorStatement|
        with counts as (
          select venue_key, count(*) as papers, bool_or(acl_id is not null) as in_anthology, min(venue) as example
          from papers where venue_key is not null group by venue_key
        )
        select coalesce(c.venue_key, t.venue) :: text, c.example :: text?, coalesce(c.papers, 0) :: int8,
               coalesce(c.in_anthology, false) :: bool, t.tier :: text?
        from counts c full join venue_tiers t on t.venue = c.venue_key
        where $1 :: text? is null
           or coalesce(c.venue_key, t.venue) ilike '%' || $1 :: text? || '%'
           or c.example ilike '%' || $1 :: text? || '%'
        order by (t.tier is null), coalesce(c.papers, 0) desc
        limit 40
      |]
  let venues = Vector.fromList [venue | (venue, _, _, _, _) <- toList rows]
  aliasRows <-
    Session.statement
      venues
      [vectorStatement|
        select a.venue :: text, a.source :: text, a.source_id :: text,
               case when a.source = 'openalex'
                 then coalesce((select min(oa_venue) from papers p where p.oa_source_id = a.source_id), a.source_id)
                 else a.source_id end :: text,
               a.manual :: bool
        from venue_aliases a where a.venue = any ($1 :: text[])
        order by a.manual desc, a.papers desc
      |]
  let aliases = Map.fromListWith (flip (<>)) [(venue, [SourceVenue {source, sourceId, name, manual}]) | (venue, source, sourceId, name, manual) <- toList aliasRows]
  pure
    [ TierRow {venue, example, papers, inAnthology, tier = tier >>= parseTier, aliases = Map.findWithDefault [] venue aliases}
    | (venue, example, papers, inAnthology, tier) <- toList rows
    ]

venuesMatching :: Text -> Session [(Text, Maybe Text, Int64)]
venuesMatching text =
  toList
    <$> Session.statement
      text
      [vectorStatement|
        select venue_key :: text, min(venue) :: text?, count(*) :: int8
        from papers
        where venue_key ilike '%' || $1 :: text || '%' or venue ilike '%' || $1 :: text || '%'
        group by venue_key
        order by (venue_key ilike $1 :: text || '%') desc, count(*) desc
        limit 20
      |]

mergeTargets :: Session [Text]
mergeTargets =
  toList
    <$> Session.statement
      ()
      [vectorStatement|
        select venue :: text from (
          select distinct venue_key as venue from papers where acl_id is not null and venue_key is not null
          union select venue from venue_tiers
        ) as targets order by venue
      |]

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
