module Citadel.Domain.Scoring
  ( Similarity (..),
    Signals (..),
    Weights (..),
    defaultWeights,
    Component (..),
    Factor (..),
    Scored (..),
    SortBy (..),
    Matching (..),
    Selection (..),
    ListQuery (..),
    pageSize,
    selectionFor,
    relevance,
    Scale (..),
    scaleOf,
    score,
    selects,
    closest,
    sortScored,
    Direction (..),
  )
where

import Citadel.Domain.Library (Entry (..), Group, Shelf, onShelf, withSubgroups)
import Citadel.Domain.Topic (Polarity (..))
import Citadel.Domain.Venue (Tier, ratedTier, tierValue)
import Data.Int (Int32, Int64)
import Data.List (sortOn)
import Data.Maybe (fromMaybe, isJust, mapMaybe)
import Data.Ord (Down (..))
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (Day, addDays, diffDays, toModifiedJulianDay)
import GHC.Generics (Generic)

-- Cosine similarities to the closest positive and negative seed of the topic.
data Similarity = Similarity
  { positive :: Double,
    negative :: Maybe Double
  }
  deriving stock (Eq, Show)

-- `textRank` is only present for papers matching the current search query.
data Signals = Signals
  { paperId :: Int64,
    publishedOn :: Day,
    citationCount :: Maybe Int32,
    authorReputation :: Maybe Double,
    similarity :: Maybe Similarity,
    verdict :: Maybe Polarity,
    entry :: Maybe Entry,
    tier :: Maybe Tier,
    inAnthology :: Bool,
    venueKey :: Maybe Text,
    textRank :: Maybe Double
  }
  deriving stock (Eq, Show)

data Weights = Weights
  { topic :: Double,
    recency :: Double,
    citations :: Double,
    authors :: Double,
    venue :: Double
  }
  deriving stock (Eq, Show)

defaultWeights :: Weights
defaultWeights = Weights {topic = 0.6, recency = 0.3, citations = 0.1, authors = 0.1, venue = 0.2}

-- `raw` is the underlying measure (cosine, age in days, citation count, weighted h-index, tier index) shown next
-- to the normalized `value` in [0, 1] that enters the weighted total.
data Component = Component
  { factor :: Factor,
    raw :: Double,
    value :: Double,
    weight :: Double
  }
  deriving stock (Eq, Show)

-- What a component of the score measures.
data Factor = TopicFit | Recency | Citations | AuthorReputation | VenueTier
  deriving stock (Eq, Show, Enum, Bounded, Generic)

-- Text match only orders search results; it is not part of the total, so searching
-- narrows the list without reshuffling it.
data Scored = Scored
  { signals :: Signals,
    components :: [Component],
    total :: Double,
    textMatch :: Maybe Double
  }
  deriving stock (Eq, Show)

data SortBy = ByTotal | ByTopic | ByText | ByRecency | ByCitations | ByAuthors | ByVenue
  deriving stock (Eq, Show, Enum, Bounded, Generic)

-- How a search finds papers: by the words of their titles and abstracts, by meaning (the
-- papers closest to the query's vector), or by the words of the user's stored PDFs.
data Matching = MatchWords | MatchMeaning | MatchFullText
  deriving stock (Eq, Show, Enum, Bounded)

-- What a paper list asks for, as read from its URL.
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

-- A period counts back from today; with a start date as well, the later start wins.
-- A group shows the papers of the groups below it too.
selectionFor :: Day -> Maybe Shelf -> [Group] -> ListQuery -> Selection
selectionFor today shelf groups q =
  Selection
    { publishedFrom = max ((\d -> addDays (1 - d) today) <$> q.days) q.from,
      publishedTo = q.to,
      shelf,
      searching = isJust q.search,
      minFit = q.topicId *> q.minRelevance,
      inVenue = q.venue,
      inGroups = withSubgroups groups <$> q.group
    }

data Selection = Selection
  { publishedFrom :: Maybe Day,
    publishedTo :: Maybe Day,
    shelf :: Maybe Shelf,
    searching :: Bool,
    minFit :: Maybe Double,
    inVenue :: Maybe Text,
    inGroups :: Maybe (Set Int64)
  }
  deriving stock (Eq, Show)

-- A paper that resembles a negative seed more than any positive one is pushed
-- down by that margin; otherwise negative seeds don't affect the score.
relevance :: Similarity -> Double
relevance s = s.positive - maybe 0 (\n -> max 0 (n - s.positive)) s.negative

-- Topic fit, citations and author reputation are scaled relative to the whole collection
-- (raw cosine similarities sit in a narrow band, counts have no upper bound), so filtering
-- afterwards keeps each paper's score and the order stable.
data Scale = Scale
  { lowestFit :: Double,
    highestFit :: Double,
    mostCited :: Double,
    bestReputation :: Double,
    bestRank :: Double
  }
  deriving stock (Eq, Show)

scaleOf :: [Signals] -> Scale
scaleOf papers =
  Scale
    { lowestFit = minimum (1 : fits),
      highestFit = maximum (0 : fits),
      mostCited = maximum (0 : map citationsOf papers),
      bestReputation = maximum (0 : mapMaybe (.authorReputation) papers),
      bestRank = maximum (0 : mapMaybe (.textRank) papers)
    }
  where
    fits = mapMaybe (fmap relevance . (.similarity)) papers

citationsOf :: Signals -> Double
citationsOf p = fromIntegral (fromMaybe 0 p.citationCount)

-- Counts are log-scaled so a few outliers don't push everyone else towards zero. Recency
-- decays absolutely.
score :: Day -> Weights -> Bool -> Scale -> [Signals] -> [Scored]
score today weights withTopic Scale {lowestFit, highestFit, mostCited, bestReputation, bestRank} = map scoreOne
  where
    scoreOne p =
      let components = [topicComponent p | withTopic] <> [recencyComponent p, citationComponent p, authorComponent p, venueComponent p]
       in Scored
            { signals = p,
              components,
              total = weightedMean components,
              textMatch = (\rank -> if bestRank <= 0 then 0 else rank / bestRank) <$> p.textRank
            }

    topicComponent p =
      let fit = maybe 0 relevance p.similarity
          value
            | Nothing <- p.similarity = 0
            | highestFit <= lowestFit = 1
            | otherwise = (fit - lowestFit) / (highestFit - lowestFit)
       in Component {factor = TopicFit, raw = fit, value, weight = weights.topic}

    recencyComponent p =
      let age = fromIntegral (max 0 (diffDays today p.publishedOn))
       in Component {factor = Recency, raw = age, value = exp (-age / 90), weight = weights.recency}

    citationComponent p =
      let cited = citationsOf p
       in Component {factor = Citations, raw = cited, value = logShare cited mostCited, weight = weights.citations}

    authorComponent p =
      let reputation = fromMaybe 0 p.authorReputation
       in Component {factor = AuthorReputation, raw = reputation, value = logShare reputation bestReputation, weight = weights.authors}

    venueComponent p =
      let tier = ratedTier p.tier p.inAnthology
       in Component {factor = VenueTier, raw = fromIntegral (fromEnum tier), value = tierValue tier, weight = weights.venue}

logShare :: Double -> Double -> Double
logShare x best = if best <= 0 then 0 else log (1 + x) / log (1 + best)

weightedMean :: [Component] -> Double
weightedMean components
  | totalWeight <= 0 = 0
  | otherwise = sum [c.value * c.weight | c <- components] / totalWeight
  where
    totalWeight = sum (map (.weight) components)

-- A positive seed always reaches its topic, whatever its similarity to the other seeds.
-- A search by meaning finds the papers closest to the query among those the list's other
-- filters let through, so a narrow list, like a library, still finds its own.
closest :: [Scored] -> [Scored]
closest = take 200 . sortOn (Down . (.signals.textRank))

selects :: Selection -> Scored -> Bool
selects selection scored =
  maybe True (s.publishedOn >=) selection.publishedFrom
    && maybe True (s.publishedOn <=) selection.publishedTo
    && maybe True (`onShelf` s.entry) selection.shelf
    && (not selection.searching || isJust s.textRank)
    && maybe True reachesTopic selection.minFit
    && maybe True atVenue selection.inVenue
    && maybe True (\groups -> maybe False (not . Set.disjoint groups . (.groups)) s.entry) selection.inGroups
  where
    s = scored.signals
    atVenue venue = (Text.toCaseFold <$> s.venueKey) == Just (Text.toCaseFold venue)
    reachesTopic minimum' = s.verdict == Just Positive || maybe False ((>= minimum') . relevance) s.similarity

data Direction = Descending | Ascending
  deriving stock (Eq, Show, Enum, Bounded, Generic)

-- Recency sorts by the date itself, since its decayed score can't tell old papers apart.
sortScored :: SortBy -> Direction -> [Scored] -> [Scored]
sortScored by = \case
  Descending -> sortOn (Down . key)
  Ascending -> sortOn key
  where
    key s = case by of
      ByTotal -> s.total
      ByTopic -> component TopicFit s
      ByText -> fromMaybe 0 s.textMatch
      ByRecency -> fromIntegral (toModifiedJulianDay s.signals.publishedOn)
      ByCitations -> component Citations s
      ByAuthors -> component AuthorReputation s
      ByVenue -> component VenueTier s
    component factor s = sum [c.value | c <- s.components, c.factor == factor]
