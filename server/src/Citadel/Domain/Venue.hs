module Citadel.Domain.Venue (Tier (..), parseTier, tierText, ratedTier, tierValue, venueKey, resolveVenue, Aliases, Cooccurrence (..), Alias (..), learnAliases) where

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

-- A paper placed at a venue nobody rated was still reviewed somewhere, so it counts as a
-- workshop paper; only one at no venue as a preprint. Preprint servers some sources name
-- as venues are rated as preprints.
ratedTier :: Maybe Tier -> Bool -> Tier
ratedTier (Just tier) _ = tier
ratedTier Nothing atVenue = if atVenue then Workshop else Preprint

tierValue :: Tier -> Double
tierValue = \case
  Tier1 -> 1
  Tier2 -> 0.7
  Workshop -> 0.4
  Preprint -> 0.1

-- Anthology ids name their venue more reliably than the proceedings titles do. Old ids name
-- a main conference's other tracks only in the proceedings' title, which also tells the
-- workshops some conferences published under their own letter (D19-5001 is a workshop at
-- EMNLP).
venueKey :: Aliases -> Maybe AclId -> Maybe Text -> Maybe Text -> Maybe Text -> Maybe Text -> Maybe Text
venueKey _ (Just aclId) proceedings _ _ _ = Just (anthologyVenue (aclIdText aclId) proceedings)
venueKey aliases Nothing _ s2Venue oaSource oaVenue =
  case catMaybes [s2Venue >>= alias "s2", oaSource >>= alias "openalex" >>= throughS2, s2Venue, oaVenue] of
    key : _ -> Just key
    [] -> Nothing
  where
    alias source key = Map.lookup (source, key) aliases
    throughS2 = Just . resolveVenue aliases

anthologyVenue :: Text -> Maybe Text -> Text
anthologyVenue aclId proceedings = case Text.splitOn "." aclId of
  year : volume : _
    | Text.length year == 4,
      Text.all isDigit year -> case Text.breakOn "-" volume of
        (venue, rest) -> withTrack venue (volumeTrack (Text.drop 1 rest))
  _ -> let venue = fromMaybe (Text.toLower (Text.take 1 aclId)) (lookup (Text.take 1 aclId) letters) in withTrack venue titleTrack
  where
    withTrack venue track
      | venue `notElem` conferences = venue
      | otherwise = case track of
          Just "ws" -> "ws"
          Just suffix -> venue <> "-" <> suffix
          Nothing -> venue
    volumeTrack = \case
      "srw" -> Just "srw"
      "demo" -> Just "demos"
      "demos" -> Just "demos"
      "tutorial" -> Just "tutorials"
      "tutorials" -> Just "tutorials"
      "industry" -> Just "industry"
      _ -> Nothing
    titleTrack
      | has "student research workshop" || has "student session" = Just "srw"
      | has "demonstration" = Just "demos"
      | has "tutorial" = Just "tutorials"
      | has "industry" = Just "industry"
      | has "workshop" = Just "ws"
      | otherwise = Nothing
    has part = maybe False ((part `Text.isInfixOf`) . Text.toLower) proceedings
    conferences = ["acl", "emnlp", "naacl", "eacl", "coling", "aacl", "ijcnlp", "conll"]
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

resolveVenue :: Aliases -> Text -> Text
resolveVenue aliases venue = Map.findWithDefault venue ("s2", venue) aliases

type Aliases = Map.Map (Text, Text) Text

data Cooccurrence = Cooccurrence
  { source :: Text,
    sourceId :: Text,
    venue :: Text,
    papers :: Int
  }
  deriving stock (Eq, Show)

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
