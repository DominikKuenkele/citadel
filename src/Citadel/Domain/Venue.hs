module Citadel.Domain.Venue (Tier (..), parseTier, tierText, tierLabel, ratedTier, tierValue) where

import Data.Text (Text)

data Tier = Tier1 | Tier2 | Workshop | Preprint
  deriving stock (Eq, Show, Enum, Bounded)

parseTier :: Text -> Maybe Tier
parseTier t = lookup t [(tierText tier, tier) | tier <- [minBound .. maxBound]]

tierText :: Tier -> Text
tierText = \case
  Tier1 -> "tier1"
  Tier2 -> "tier2"
  Workshop -> "workshop"
  Preprint -> "preprint"

tierLabel :: Tier -> Text
tierLabel = \case
  Tier1 -> "Tier 1"
  Tier2 -> "Tier 2"
  Workshop -> "Workshop"
  Preprint -> "Preprint"

-- The Anthology only holds peer-reviewed work, so an unrated venue of it counts as a
-- workshop; any other unrated venue as a preprint.
ratedTier :: Maybe Tier -> Bool -> Tier
ratedTier (Just tier) _ = tier
ratedTier Nothing inAnthology = if inAnthology then Workshop else Preprint

tierValue :: Tier -> Double
tierValue = \case
  Tier1 -> 1
  Tier2 -> 0.7
  Workshop -> 0.4
  Preprint -> 0.1
