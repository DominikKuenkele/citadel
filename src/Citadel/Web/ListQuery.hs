module Citadel.Web.ListQuery
  ( ListQuery (..),
    parseListQuery,
    listUrl,
    sortName,
    pageSize,
  )
where

import Citadel.Domain.Scoring (SortBy (..))
import Data.Int (Int64)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Text.Read (readMaybe)

data ListQuery = ListQuery
  { days :: Maybe Integer,
    topicId :: Maybe Int64,
    minRelevance :: Maybe Double,
    sortBy :: SortBy,
    page :: Int
  }

pageSize :: Int
pageSize = 20

-- Form fields arrive as text; an emptied field means "no filter", and a missing
-- `days` falls back to the given default so the first visit shows recent papers.
parseListQuery :: Maybe Integer -> Maybe Text -> Maybe Text -> Maybe Text -> Maybe Text -> Maybe Int -> ListQuery
parseListQuery defaultDays days topic minimum' sort page =
  ListQuery
    { days = maybe defaultDays number days,
      topicId = topic >>= number,
      minRelevance = minimum' >>= number,
      sortBy = fromMaybe ByTotal (sort >>= \s -> lookup s [(sortName b, b) | b <- [minBound .. maxBound]]),
      page = max 1 (fromMaybe 1 page)
    }
  where
    number :: (Read a) => Text -> Maybe a
    number = readMaybe . Text.unpack . Text.strip

sortName :: SortBy -> Text
sortName = \case
  ByTotal -> "total"
  ByTopic -> "topic"
  ByRecency -> "recency"
  ByCitations -> "citations"

listUrl :: Text -> ListQuery -> Text
listUrl path q =
  path
    <> "?"
    <> Text.intercalate
      "&"
      [ "days=" <> foldMap showText q.days,
        "topic=" <> foldMap showText q.topicId,
        "min=" <> foldMap showText q.minRelevance,
        "sort=" <> sortName q.sortBy,
        "page=" <> showText q.page
      ]

showText :: (Show a) => a -> Text
showText = Text.pack . show
