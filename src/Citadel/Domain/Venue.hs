module Citadel.Domain.Venue (Tier (..), parseTier, tierText, tierLabel, ratedTier, tierValue, venueKey) where

import Citadel.Domain.AclId (AclId, aclIdText)
import Data.Char (isDigit)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text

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

-- The venue a paper is rated by. Anthology ids name their venue more reliably than the
-- proceedings titles do: new ids by their volume (2026.acl-long.12 and 2024.acl-short.3 are
-- both acl, 2026.findings-emnlp.3 is findings), old ids by their first letter (P19-1001 is
-- acl, W19-1001 one of the workshops). Other papers use Semantic Scholar's venue name, or
-- OpenAlex's if it has none.
venueKey :: Maybe AclId -> Maybe Text -> Maybe Text -> Maybe Text
venueKey (Just aclId) _ _ = Just (anthologyVenue (aclIdText aclId))
venueKey Nothing s2Venue oaVenue = case s2Venue of
  Just v -> Just v
  Nothing -> oaVenue

anthologyVenue :: Text -> Text
anthologyVenue aclId = case Text.splitOn "." aclId of
  year : volume : _ | Text.length year == 4, Text.all isDigit year -> fst (Text.breakOn "-" volume)
  _ -> fromMaybe (Text.toLower (Text.take 1 aclId)) (lookup (Text.take 1 aclId) letters)
  where
    letters =
      [ ("A", "anlp"),
        ("C", "coling"),
        ("D", "emnlp"),
        ("E", "eacl"),
        ("F", "jeptalnrecital"),
        ("H", "hlt"),
        ("I", "ijcnlp"),
        ("J", "cl"),
        ("K", "conll"),
        ("L", "lrec"),
        ("M", "muc"),
        ("N", "naacl"),
        ("O", "rocling"),
        ("P", "acl"),
        ("Q", "tacl"),
        ("R", "ranlp"),
        ("S", "semeval"),
        ("T", "tinlap"),
        ("U", "alta"),
        ("W", "ws"),
        ("X", "tipster"),
        ("Y", "paclic")
      ]
