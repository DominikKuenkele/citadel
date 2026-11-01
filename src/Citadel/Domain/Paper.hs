module Citadel.Domain.Paper
  ( ArxivPaper (..),
    Enrichment (..),
    Citations (..),
    StoredPaper (..),
    weightedHIndex,
  )
where

import Citadel.Domain.ArxivId (ArxivId)
import Data.Int (Int32, Int64)
import Data.Text (Text)
import Data.Time (Day)

data ArxivPaper = ArxivPaper
  { arxivId :: ArxivId,
    title :: Text,
    abstract :: Text,
    authors :: [Text],
    comment :: Maybe Text,
    publishedOn :: Day
  }
  deriving stock (Eq, Show)

data Enrichment = Enrichment
  { corpusId :: Int64,
    tldr :: Maybe Text,
    venue :: Maybe Text,
    citationCount :: Int32,
    embedding :: Maybe [Float],
    authorHIndexes :: [Maybe Int32]
  }
  deriving stock (Eq, Show)

-- What changes about a paper after it was first enriched.
data Citations = Citations
  { citationCount :: Int32,
    venue :: Maybe Text,
    authorHIndexes :: [Maybe Int32]
  }
  deriving stock (Eq, Show)

data StoredPaper = StoredPaper
  { paperId :: Int64,
    arxivId :: ArxivId,
    title :: Text,
    abstract :: Text,
    authors :: [Text],
    comment :: Maybe Text,
    venue :: Maybe Text,
    tldr :: Maybe Text,
    citationCount :: Maybe Int32,
    publishedOn :: Day,
    authorHIndexes :: [Maybe Int32]
  }
  deriving stock (Eq, Show)

-- Weighted like the old project: the first author counts most, the last (usually the
-- senior author) a bit less, everyone in between little. Unknown h-indexes count as 0.
weightedHIndex :: [Maybe Int32] -> Double
weightedHIndex [] = 0
weightedHIndex hIndexes =
  sum (zipWith (*) weights values) / sum weights
  where
    count = length hIndexes
    values = map (maybe 0 fromIntegral) hIndexes
    weights = [weightAt i | i <- [0 .. count - 1]]
    weightAt i
      | i == 0 = 1.0
      | i == count - 1 = 0.8
      | otherwise = 0.4
