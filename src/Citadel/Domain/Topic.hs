module Citadel.Domain.Topic
  ( Topic (..),
    Seed (..),
    Polarity (..),
    polarityText,
    parsePolarity,
  )
where

import Data.Int (Int64)
import Data.Text (Text)

data Topic = Topic
  { topicId :: Int64,
    name :: Text
  }
  deriving stock (Eq, Show)

data Seed = Seed
  { topicId :: Int64,
    paperId :: Int64,
    arxivId :: Text,
    title :: Text,
    polarity :: Polarity,
    hasEmbedding :: Bool
  }
  deriving stock (Eq, Show)

data Polarity = Positive | Negative
  deriving stock (Eq, Show)

polarityText :: Polarity -> Text
polarityText Positive = "positive"
polarityText Negative = "negative"

parsePolarity :: Text -> Maybe Polarity
parsePolarity "positive" = Just Positive
parsePolarity "negative" = Just Negative
parsePolarity _ = Nothing
