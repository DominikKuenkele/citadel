module Citadel.Domain.Scoring
  ( Similarity (..),
    Signals (..),
    Weights (..),
    Component (..),
    Scored (..),
    SortBy (..),
    relevance,
    reachesTopic,
    score,
    sortScored,
  )
where

import Citadel.Domain.Topic (Polarity (..))
import Data.Int (Int32, Int64)
import Data.List (sortOn)
import Data.Maybe (fromMaybe, mapMaybe)
import Data.Ord (Down (..))
import Data.Text (Text)
import Data.Time (Day, diffDays)

-- Cosine similarities to the closest positive and negative seed of the topic.
data Similarity = Similarity
  { positive :: Double,
    negative :: Maybe Double
  }
  deriving stock (Eq, Show)

data Signals = Signals
  { paperId :: Int64,
    publishedOn :: Day,
    citationCount :: Maybe Int32,
    similarity :: Maybe Similarity,
    verdict :: Maybe Polarity,
    onReadingList :: Bool
  }
  deriving stock (Eq, Show)

data Weights = Weights
  { topic :: Double,
    recency :: Double,
    citations :: Double
  }
  deriving stock (Eq, Show)

-- `raw` is the underlying measure (cosine, age in days, citation count) shown next
-- to the normalized `value` in [0, 1] that enters the weighted total.
data Component = Component
  { name :: Text,
    raw :: Double,
    value :: Double,
    weight :: Double
  }
  deriving stock (Eq, Show)

data Scored = Scored
  { signals :: Signals,
    components :: [Component],
    total :: Double
  }
  deriving stock (Eq, Show)

data SortBy = ByTotal | ByTopic | ByRecency | ByCitations
  deriving stock (Eq, Show, Enum, Bounded)

-- A paper that resembles a negative seed more than any positive one is pushed
-- down by that margin; otherwise negative seeds don't affect the score.
relevance :: Similarity -> Double
relevance s = s.positive - maybe 0 (\n -> max 0 (n - s.positive)) s.negative

-- A positive seed always reaches its topic, whatever its similarity to the other seeds.
reachesTopic :: Double -> Signals -> Bool
reachesTopic minRelevance signals =
  signals.verdict == Just Positive || maybe False ((>= minRelevance) . relevance) signals.similarity

-- Topic fit and citations are scaled relative to the papers being scored: raw cosine
-- similarities sit in a narrow band and would otherwise be drowned by the other
-- components. Recency decays absolutely, so a list of old papers stays old.
score :: Day -> Weights -> Bool -> [Signals] -> [Scored]
score today weights withTopic papers = map scoreOne papers
  where
    fits = mapMaybe (fmap relevance . (.similarity)) papers
    lowestFit = minimum (1 : fits)
    highestFit = maximum (0 : fits)
    mostCited = maximum (0 : map citationsOf papers)
    citationsOf p = fromIntegral (fromMaybe 0 p.citationCount) :: Double

    scoreOne p =
      let components =
            [topicComponent p | withTopic] <> [recencyComponent p, citationComponent p]
       in Scored {signals = p, components, total = weightedMean components}

    topicComponent p =
      let fit = maybe 0 relevance p.similarity
          value
            | Nothing <- p.similarity = 0
            | highestFit <= lowestFit = 1
            | otherwise = (fit - lowestFit) / (highestFit - lowestFit)
       in Component {name = "topic", raw = fit, value, weight = weights.topic}

    recencyComponent p =
      let age = fromIntegral (max 0 (diffDays today p.publishedOn))
       in Component {name = "recency", raw = age, value = exp (-age / 90), weight = weights.recency}

    citationComponent p =
      let cited = citationsOf p
          value = if mostCited <= 0 then 0 else log (1 + cited) / log (1 + mostCited)
       in Component {name = "citations", raw = cited, value, weight = weights.citations}

weightedMean :: [Component] -> Double
weightedMean components
  | totalWeight <= 0 = 0
  | otherwise = sum [c.value * c.weight | c <- components] / totalWeight
  where
    totalWeight = sum (map (.weight) components)

sortScored :: SortBy -> [Scored] -> [Scored]
sortScored by = sortOn (Down . key)
  where
    key s = case by of
      ByTotal -> s.total
      ByTopic -> component "topic" s
      ByRecency -> component "recency" s
      ByCitations -> component "citations" s
    component name s = sum [c.value | c <- s.components, c.name == name]
