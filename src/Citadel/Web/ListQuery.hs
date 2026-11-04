module Citadel.Web.ListQuery
  ( parseListQuery,
    listUrl,
    sortName,
  )
where

import Citadel.Domain.Scoring (Direction (..), ListQuery (..), SortBy (..))
import Control.Monad (join, mfilter)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (decodeUtf8Lenient, encodeUtf8)
import Data.Time.Format.ISO8601 (iso8601ParseM, iso8601Show)
import Network.HTTP.Types (Query)
import Network.HTTP.Types.URI (urlEncode)
import Text.Read (readMaybe)

-- Form fields arrive as text; an emptied field means "no filter".
parseListQuery :: Query -> ListQuery
parseListQuery query =
  ListQuery
    { search = mfilter (not . Text.null) (Text.strip <$> param "q"),
      days = param "days" >>= number,
      from,
      to,
      topicId = param "topic" >>= number,
      minRelevance = param "min" >>= number,
      venue = mfilter (not . Text.null) (Text.strip <$> param "venue"),
      group = param "group" >>= number,
      compact = param "view" == Just "compact",
      groupView = param "tree" == Just "on",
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
        "venue=" <> foldMap encode q.venue,
        "group=" <> foldMap showText q.group,
        "view=" <> (if q.compact then "compact" else ""),
        "tree=" <> (if q.groupView then "on" else ""),
        "sort=" <> sortName q.sortBy,
        "dir=" <> (if q.direction == Ascending then "asc" else "desc"),
        "page=" <> showText q.page
      ]

showText :: (Show a) => a -> Text
showText = Text.pack . show

encode :: Text -> Text
encode = decodeUtf8Lenient . urlEncode True . encodeUtf8
