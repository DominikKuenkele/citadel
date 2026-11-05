module Citadel.Domain.Venue (Tier (..), parseTier, tierText, tierLabel, ratedTier, tierValue, venueKey, resolveVenue, Aliases, Cooccurrence (..), Alias (..), learnAliases) where

import Citadel.Domain.AclId (AclId, aclIdText)
import Data.Char (isDigit)
import Data.List (sortOn)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, fromMaybe)
import Data.Ord (Down (..))
import Data.Text (Text)
import Data.Text qualified as Text
import GHC.Generics (Generic)

data Tier = Tier1 | Tier2 | Workshop | Preprint
  deriving stock (Eq, Show, Enum, Bounded, Generic)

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
-- acl, W19-1001 one of the workshops). Other papers go by what their sources' venues stand
-- for: Semantic Scholar's venue by name, then OpenAlex's by source id, whose alias may be a
-- Semantic Scholar name with an alias of its own. Without one, Semantic Scholar's name, or
-- OpenAlex's, names the venue.
venueKey :: Aliases -> Maybe AclId -> Maybe Text -> Maybe Text -> Maybe Text -> Maybe Text
venueKey _ (Just aclId) _ _ _ = Just (anthologyVenue (aclIdText aclId))
venueKey aliases Nothing s2Venue oaSource oaVenue =
  case catMaybes [s2Venue >>= alias "s2", oaSource >>= alias "openalex" >>= throughS2, s2Venue, oaVenue] of
    key : _ -> Just key
    [] -> Nothing
  where
    alias source key = Map.lookup (source, key) aliases
    throughS2 = Just . resolveVenue aliases

-- A venue named by Semantic Scholar's name stands for that name's alias, if it has one.
resolveVenue :: Aliases -> Text -> Text
resolveVenue aliases venue = Map.findWithDefault venue ("s2", venue) aliases

-- What a source's venue stands for, by source ("s2" or "openalex") and the source's key.
type Aliases = Map.Map (Text, Text) Text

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

-- How many papers a source places at one of its venues (by the source's venue id) that
-- have a given venue key.
data Cooccurrence = Cooccurrence
  { source :: Text,
    sourceId :: Text,
    venue :: Text,
    papers :: Int
  }
  deriving stock (Eq, Show)

-- That a source's venue stands for a venue, and on how many papers and what share of
-- them this rests.
data Alias = Alias
  { source :: Text,
    sourceId :: Text,
    venue :: Text,
    papers :: Int,
    share :: Double
  }
  deriving stock (Eq, Show)

-- A source's venue stands for a venue when at least five of its papers share one venue
-- and at least 90% of them do: a few workshops held with a conference still map it to the
-- conference, while a source venue split between several stays unmapped.
learnAliases :: [Cooccurrence] -> [Alias]
learnAliases counts =
  [ Alias {source, sourceId, venue, papers = top, share}
  | ((source, sourceId), byVenue) <- Map.toList grouped,
    let total = sum (map snd byVenue),
    (venue, top) : _ <- [sortOn (Down . snd) byVenue],
    let share = fromIntegral top / fromIntegral total,
    total >= 5,
    share >= 0.9
  ]
  where
    grouped = Map.fromListWith (<>) [((c.source, c.sourceId), [(c.venue, c.papers)]) | c <- counts]
