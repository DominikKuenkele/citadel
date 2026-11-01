module Citadel.Domain.Digest
  ( Candidate (..),
    Similarity (..),
    relevance,
    rankByTopic,
  )
where

import Citadel.Domain.Paper (StoredPaper)
import Citadel.Domain.Topic (Polarity)
import Data.Int (Int64)
import Data.List (sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Ord (Down (..))

data Candidate = Candidate
  { topicId :: Int64,
    paper :: StoredPaper,
    similarity :: Similarity,
    verdict :: Maybe Polarity
  }
  deriving stock (Eq, Show)

-- Cosine similarities to the closest positive and negative seed of the topic.
data Similarity = Similarity
  { positive :: Double,
    negative :: Maybe Double
  }
  deriving stock (Eq, Show)

-- A paper that resembles a dismissed paper more than any saved one is pushed
-- down by that margin; otherwise negative seeds don't affect the score.
relevance :: Similarity -> Double
relevance s = s.positive - maybe 0 (\n -> max 0 (n - s.positive)) s.negative

rankByTopic :: Int -> [Candidate] -> Map Int64 [(Double, Candidate)]
rankByTopic limit candidates =
  take limit . sortOn (Down . fst) <$> Map.fromListWith (<>) [(c.topicId, [(relevance c.similarity, c)]) | c <- candidates]
