module Citadel.Domain.Paper (ArxivPaper (..), Enrichment (..)) where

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
    embedding :: Maybe [Float]
  }
  deriving stock (Eq, Show)
