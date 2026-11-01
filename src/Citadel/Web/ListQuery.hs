module Citadel.Web.ListQuery
  ( ListQuery (..),
    parseListQuery,
    listUrl,
    sortName,
    pageSize,
  )
where

import Citadel.Domain.Scoring (SortBy (..))
import Control.Monad (mfilter)
import Data.Int (Int64)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (decodeUtf8, encodeUtf8)
import Network.HTTP.Types.URI (urlEncode)
import Text.Read (readMaybe)

data ListQuery = ListQuery
  { search :: Maybe Text,
    days :: Maybe Integer,
    topicId :: Maybe Int64,
    minRelevance :: Maybe Double,
    sortBy :: SortBy,
    page :: Int
  }

pageSize :: Int
pageSize = 20

-- Form fields arrive as text; an emptied field means "no filter", and a missing
-- `days` falls back to the given default so the first visit shows recent papers.
parseListQuery :: Maybe Integer -> Maybe Text -> Maybe Text -> Maybe Text -> Maybe Text -> Maybe Text -> Maybe Int -> ListQuery
parseListQuery defaultDays search days topic minimum' sort page =
  ListQuery
    { search = mfilter (not . Text.null) (Text.strip <$> search),
      days = maybe defaultDays number days,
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
  ByText -> "text"
  ByRecency -> "recency"
  ByCitations -> "citations"
  ByAuthors -> "authors"
  ByVenue -> "venue"

listUrl :: Text -> ListQuery -> Text
listUrl path q =
  path
    <> "?"
    <> Text.intercalate
      "&"
      [ "q=" <> foldMap encode q.search,
        "days=" <> foldMap showText q.days,
        "topic=" <> foldMap showText q.topicId,
        "min=" <> foldMap showText q.minRelevance,
        "sort=" <> sortName q.sortBy,
        "page=" <> showText q.page
      ]

showText :: (Show a) => a -> Text
showText = Text.pack . show

encode :: Text -> Text
encode = decodeUtf8 . urlEncode True . encodeUtf8
