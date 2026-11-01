module Citadel.Web.ListQuery
  ( ListQuery (..),
    parseListQuery,
    listUrl,
    sortName,
    pageSize,
  )
where

import Citadel.Domain.Scoring (Direction (..), SortBy (..))
import Control.Monad (join, mfilter)
import Data.Int (Int64)
import Data.Maybe (fromMaybe, isJust)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (decodeUtf8Lenient, encodeUtf8)
import Data.Time (Day)
import Data.Time.Format.ISO8601 (iso8601ParseM, iso8601Show)
import Network.HTTP.Types (Query)
import Network.HTTP.Types.URI (urlEncode)
import Text.Read (readMaybe)

data ListQuery = ListQuery
  { search :: Maybe Text,
    days :: Maybe Integer,
    from :: Maybe Day,
    to :: Maybe Day,
    topicId :: Maybe Int64,
    minRelevance :: Maybe Double,
    sortBy :: SortBy,
    direction :: Direction,
    page :: Int
  }
  deriving stock (Eq, Show)

pageSize :: Int
pageSize = 20

-- Form fields arrive as text; an emptied field means "no filter". Without any date
-- filter `days` falls back to the given default, so the first visit shows recent papers.
parseListQuery :: Maybe Integer -> Query -> ListQuery
parseListQuery defaultDays query =
  ListQuery
    { search = mfilter (not . Text.null) (Text.strip <$> param "q"),
      days = case param "days" of
        Just raw -> number raw
        Nothing | isJust from || isJust to -> Nothing
        Nothing -> defaultDays,
      from,
      to,
      topicId = param "topic" >>= number,
      minRelevance = param "min" >>= number,
      sortBy = fromMaybe ByTotal (param "sort" >>= \s -> lookup s [(sortName b, b) | b <- [minBound .. maxBound]]),
      direction = if param "dir" == Just "asc" then Ascending else Descending,
      page = max 1 (fromMaybe 1 (param "page" >>= number))
    }
  where
    param key = decodeUtf8Lenient <$> join (lookup (encodeUtf8 key) query)
    from = param "from" >>= date
    to = param "to" >>= date
    number :: (Read a) => Text -> Maybe a
    number = readMaybe . Text.unpack . Text.strip
    date = iso8601ParseM . Text.unpack . Text.strip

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
        "from=" <> foldMap (Text.pack . iso8601Show) q.from,
        "to=" <> foldMap (Text.pack . iso8601Show) q.to,
        "topic=" <> foldMap showText q.topicId,
        "min=" <> foldMap showText q.minRelevance,
        "sort=" <> sortName q.sortBy,
        "dir=" <> (if q.direction == Ascending then "asc" else "desc"),
        "page=" <> showText q.page
      ]

showText :: (Show a) => a -> Text
showText = Text.pack . show

encode :: Text -> Text
encode = decodeUtf8Lenient . urlEncode True . encodeUtf8
