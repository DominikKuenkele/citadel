module Citadel.Domain.Topic
  ( Topic (..),
    Seed (..),
    Polarity (..),
    polarityText,
    parsePolarity,
  )
where

import Citadel.Domain.Paper (PaperIds)
import Data.Int (Int64)
import Data.Text (Text)
import GHC.Generics (Generic)

data Topic = Topic
  { topicId :: Int64,
    name :: Text
  }
  deriving stock (Eq, Show)

data Seed = Seed
  { topicId :: Int64,
    paperId :: Int64,
    ids :: PaperIds,
    title :: Text,
    polarity :: Polarity,
    hasEmbedding :: Bool
  }
  deriving stock (Eq, Show)

data Polarity = Positive | Negative
  deriving stock (Eq, Show, Enum, Bounded, Generic)

polarityText :: Polarity -> Text
polarityText Positive = "positive"
polarityText Negative = "negative"

parsePolarity :: Text -> Maybe Polarity
parsePolarity "positive" = Just Positive
parsePolarity "negative" = Just Negative
parsePolarity _ = Nothing
