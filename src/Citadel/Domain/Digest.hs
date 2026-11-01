module Citadel.Domain.Digest
  ( Candidate (..),
    Similarity (..),
    relevance,
    rankByTopic,
    belongsTo,
  )
where

import Citadel.Domain.Paper (StoredPaper)
import Citadel.Domain.Topic (Polarity (..))
import Data.Int (Int64)
import Data.List (sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Ord (Down (..))

data Candidate = Candidate
  { topicId :: Int64,
    paper :: StoredPaper,
    similarity :: Similarity,
    verdict :: Maybe Polarity,
    onReadingList :: Bool
  }
  deriving stock (Eq, Show)

-- Cosine similarities to the closest positive and negative seed of the topic.
data Similarity = Similarity
  { positive :: Double,
    negative :: Maybe Double
  }
  deriving stock (Eq, Show)

-- A paper that resembles a negative seed more than any positive one is pushed
-- down by that margin; otherwise negative seeds don't affect the score.
relevance :: Similarity -> Double
relevance s = s.positive - maybe 0 (\n -> max 0 (n - s.positive)) s.negative

rankByTopic :: Int -> [Candidate] -> Map Int64 [(Double, Candidate)]
rankByTopic limit candidates =
  take limit . sortOn (Down . fst) <$> Map.fromListWith (<>) [(c.topicId, [(relevance c.similarity, c)]) | c <- candidates]

-- A positive seed always belongs to its topic, whatever its similarity to the other seeds.
belongsTo :: Double -> Int64 -> Candidate -> Bool
belongsTo minRelevance topicId candidate =
  candidate.topicId == topicId
    && (candidate.verdict == Just Positive || relevance candidate.similarity >= minRelevance)
