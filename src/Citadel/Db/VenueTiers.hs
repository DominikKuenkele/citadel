{-# LANGUAGE QuasiQuotes #-}

module Citadel.Db.VenueTiers (TierRow (..), tierRows, setTier) where

import Citadel.Domain.Venue (Tier, parseTier, tierText)
import Data.Foldable (toList)
import Data.Int (Int64)
import Data.Text (Text)
import Hasql.Session (Session)
import Hasql.Session qualified as Session
import Hasql.TH (resultlessStatement, vectorStatement)

-- A venue as rated in Settings, with one of its proceedings titles to tell the
-- Anthology's short keys apart.
data TierRow = TierRow
  { venue :: Text,
    example :: Maybe Text,
    papers :: Int64,
    inAnthology :: Bool,
    tier :: Maybe Tier
  }

-- Rated venues first, then the ones with the most papers; the filter matches the key
-- or the proceedings title.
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
  pure [TierRow {venue, example, papers, inAnthology, tier = tier >>= parseTier} | (venue, example, papers, inAnthology, tier) <- toList rows]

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
