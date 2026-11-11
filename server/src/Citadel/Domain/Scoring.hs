{-# LANGUAGE BangPatterns #-}

module Citadel.Domain.Scoring
  ( Similarity (..),
    Signals (..),
    Weights (..),
    defaultWeights,
    Component (..),
    Factor (..),
    Scored (..),
    SortBy (..),
    sortFor,
    Matching (..),
    Selection (..),
    ListQuery (..),
    pageSize,
    selectionFor,
    relevance,
    Scale (..),
    fitRange,
    citationRate,
    score,
    selects,
    sortScored,
    Direction (..),
  )
where

import Citadel.Domain.Library (Entry (..), Group, Shelf, onShelf, withSubgroups)
import Citadel.Domain.Topic (Polarity (..))
import Citadel.Domain.Venue (Tier, ratedTier, tierValue)
import Data.Int (Int32, Int64)
import Data.List (sortOn)
import Data.Maybe (fromMaybe, isJust)
import Data.Ord (Down (..))
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (Day, addDays, diffDays, toModifiedJulianDay)
import GHC.Generics (Generic)

data Similarity = Similarity
  { positive :: Double,
    negative :: Maybe Double
  }
  deriving stock (Eq, Show)

data Signals = Signals
  { paperId :: Int64,
    publishedOn :: Day,
    citationCount :: Maybe Int32,
    authorReputation :: Maybe Double,
    similarity :: Maybe Similarity,
    verdict :: Maybe Polarity,
    entry :: Maybe Entry,
    tier :: Maybe Tier,
    venueKey :: Maybe Text,
    textMatch :: Maybe Double
  }
  deriving stock (Eq, Show)

data Weights = Weights
  { topic :: Double,
    citations :: Double,
    authors :: Double,
    venue :: Double
  }
  deriving stock (Eq, Show)

defaultWeights :: Weights
defaultWeights = Weights {topic = 0.6, citations = 0.3, authors = 0.1, venue = 0.2}

data Component = Component
  { factor :: Factor,
    raw :: Double,
    value :: Double,
    weight :: Double
  }
  deriving stock (Eq, Show)

data Factor = TopicFit | Citations | AuthorReputation | VenueTier
  deriving stock (Eq, Show, Enum, Bounded, Generic)

data Scored = Scored
  { signals :: Signals,
    components :: [Component],
    total :: Double
  }
  deriving stock (Eq, Show)

data SortBy = ByTotal | ByTopic | ByText | ByRecency | ByCitations | ByAuthors | ByVenue
  deriving stock (Eq, Show, Enum, Bounded, Generic)

sortFor :: Maybe Text -> Maybe SortBy -> SortBy
sortFor search = fromMaybe (if isJust search then ByText else ByTotal)

data Matching = MatchWords | MatchMeaning | MatchFullText
  deriving stock (Eq, Show, Enum, Bounded)

data ListQuery = ListQuery
  { search :: Maybe Text,
    matching :: Matching,
    days :: Maybe Integer,
    from :: Maybe Day,
    to :: Maybe Day,
    topicId :: Maybe Int64,
    minRelevance :: Maybe Double,
    venue :: Maybe Text,
    group :: Maybe Int64,
    sortBy :: SortBy,
    direction :: Direction,
    page :: Int
  }
  deriving stock (Eq, Show)

pageSize :: Int
pageSize = 20

selectionFor :: Day -> Maybe Shelf -> [Group] -> ListQuery -> Selection
selectionFor today shelf groups q =
  Selection
    { publishedFrom = max ((\d -> addDays (1 - d) today) <$> q.days) q.from,
      publishedTo = q.to,
      shelf,
      minFit = q.topicId *> q.minRelevance,
      inVenue = q.venue,
      inGroups = withSubgroups groups <$> q.group
    }

data Selection = Selection
  { publishedFrom :: Maybe Day,
    publishedTo :: Maybe Day,
    shelf :: Maybe Shelf,
    minFit :: Maybe Double,
    inVenue :: Maybe Text,
    inGroups :: Maybe (Set Int64)
  }
  deriving stock (Eq, Show)

relevance :: Similarity -> Double
relevance s = s.positive - maybe 0 (\n -> max 0 (n - s.positive)) s.negative

-- Topic fit, citations and author reputation are scaled relative to the whole collection
-- (raw cosine similarities sit in a narrow band, counts have no upper bound), so filtering
-- afterwards keeps each paper's score and the order stable.
data Scale = Scale
  { lowestFit :: Double,
    highestFit :: Double,
    highestRate :: Double,
    bestReputation :: Double
  }
  deriving stock (Eq, Show)

fitRange :: [Similarity] -> (Double, Double)
fitRange fits = (minimum (1 : map relevance fits), maximum (0 : map relevance fits))

citationsOf :: Signals -> Double
citationsOf p = fromIntegral (fromMaybe 0 p.citationCount)

rateOf :: Day -> Signals -> Double
rateOf today p = citationRate today p.publishedOn (citationsOf p)

-- Citations per year, discounted further by age: the field moves on, so of two papers cited
-- at the same rate the newer one matters more now. Papers under a year old count their
-- citations as they are, so a few early ones don't make a high rate.
citationRate :: Day -> Day -> Double -> Double
citationRate today publishedOn cited = cited / max 1 (fromIntegral (diffDays today publishedOn) / 365.25) ** 1.5

-- Counts are log-scaled so a few outliers don't push everyone else towards zero. How recent
-- a paper is only enters through its citation rate; the date filters show what is new.
score :: Day -> Weights -> Bool -> Scale -> [Signals] -> [Scored]
score today weights withTopic Scale {lowestFit, highestFit, highestRate, bestReputation} = map scoreOne
  where
    -- The total comes straight from the values; the components, which only a shown paper
    -- needs, are built from them when asked for.
    scoreOne p =
      let !fit = maybe 0 relevance p.similarity
          !fitValue
            | Nothing <- p.similarity = 0
            | highestFit <= lowestFit = 1
            | otherwise = (fit - lowestFit) / (highestFit - lowestFit)
          !rate = rateOf today p
          !rateValue = logShare rate highestRate
          !reputation = fromMaybe 0 p.authorReputation
          !reputationValue = logShare reputation bestReputation
          tier = ratedTier p.tier (isJust p.venueKey)
          !tierScore = tierValue tier
          weighted = (if withTopic then weights.topic * fitValue else 0) + weights.citations * rateValue + weights.authors * reputationValue + weights.venue * tierScore
       in Scored
            { signals = p,
              components =
                [Component {factor = TopicFit, raw = fit, value = fitValue, weight = weights.topic} | withTopic]
                  <> [ Component {factor = Citations, raw = rate, value = rateValue, weight = weights.citations},
                       Component {factor = AuthorReputation, raw = reputation, value = reputationValue, weight = weights.authors},
                       Component {factor = VenueTier, raw = fromIntegral (fromEnum tier), value = tierScore, weight = weights.venue}
                     ],
              total = if totalWeight <= 0 then 0 else weighted / totalWeight
            }
    totalWeight = (if withTopic then weights.topic else 0) + weights.citations + weights.authors + weights.venue

logShare :: Double -> Double -> Double
logShare x best = if best <= 0 then 0 else min 1 (log (1 + x) / log (1 + best))

selects :: Selection -> Signals -> Bool
selects selection s =
  maybe True (s.publishedOn >=) selection.publishedFrom
    && maybe True (s.publishedOn <=) selection.publishedTo
    && maybe True (`onShelf` s.entry) selection.shelf
    && maybe True reachesTopic selection.minFit
    && maybe True atVenue selection.inVenue
    && maybe True (\groups -> maybe False (not . Set.disjoint groups . (.groups)) s.entry) selection.inGroups
  where
    atVenue venue = (Text.toCaseFold <$> s.venueKey) == Just (Text.toCaseFold venue)
    reachesTopic minimum' = s.verdict == Just Positive || maybe False ((>= minimum') . relevance) s.similarity

data Direction = Descending | Ascending
  deriving stock (Eq, Show, Enum, Bounded, Generic)

sortScored :: SortBy -> Direction -> [Scored] -> [Scored]
sortScored by = \case
  Descending -> sortOn (Down . key)
  Ascending -> sortOn key
  where
    key s = case by of
      ByTotal -> s.total
      ByTopic -> component TopicFit s
      ByText -> fromMaybe 0 s.signals.textMatch
      ByRecency -> fromIntegral (toModifiedJulianDay s.signals.publishedOn)
      ByCitations -> component Citations s
      ByAuthors -> component AuthorReputation s
      ByVenue -> component VenueTier s
    component factor s = sum [c.value | c <- s.components, c.factor == factor]
