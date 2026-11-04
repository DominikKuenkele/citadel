module Citadel.Sources.Anthology (Snapshot (..), fetchIfChanged, parseBibTeX) where

import Citadel.Domain.AclId (parseAclId)
import Citadel.Domain.Latex (fromLatex)
import Citadel.Domain.Paper (AnthologyPaper (..), DatePrecision (..))
import Citadel.Sources.Http (Endpoint (..), sendConditional)
import Citadel.Telemetry (traced)
import Codec.Compression.GZip qualified as GZip
import Control.Applicative ((<|>))
import Data.Attoparsec.Text qualified as A
import Data.Attoparsec.Text.Lazy qualified as Lazy
import Data.ByteString (ByteString)
import Data.Char (isAlpha, isAlphaNum, isDigit, toLower)
import Data.Maybe (isNothing, listToMaybe, mapMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Lazy qualified as Lazy.Text
import Data.Text.Lazy.Encoding qualified as Lazy.Text
import Data.Time (fromGregorian)
import Network.HTTP.Client (parseRequest)
import Text.Read (readMaybe)

data Snapshot = Snapshot
  { etag :: Maybe ByteString,
    papers :: [Maybe AnthologyPaper]
  }

-- The dump is regenerated whenever the Anthology changes; asking with the last ETag
-- skips the 45 MB download when nothing did.
fetchIfChanged :: Endpoint -> Maybe ByteString -> IO (Maybe Snapshot)
fetchIfChanged endpoint lastEtag = traced "anthology.fetch" $ do
  request <- parseRequest (Text.unpack (endpoint.baseUrl <> "/anthology+abstracts.bib.gz"))
  fmap (\(etag, body) -> Snapshot {etag, papers = parseBibTeX (Lazy.Text.decodeUtf8 (GZip.decompress body))})
    <$> sendConditional endpoint.manager request lastEtag

-- Entries are parsed lazily one at a time, so the whole dump never has to be in memory.
-- Volumes (@proceedings, @book) are skipped; entries that can't be read become
-- Nothing so they can be counted.
parseBibTeX :: Lazy.Text.Text -> [Maybe AnthologyPaper]
parseBibTeX input = case Lazy.parse (A.skipSpace *> entry) input of
  Lazy.Done rest (kind, key, fields)
    | kind `elem` ["inproceedings", "article"] -> paper kind key fields : parseBibTeX rest
    | otherwise -> parseBibTeX rest
  Lazy.Fail rest _ _
    | Lazy.Text.null (Lazy.Text.strip rest) -> []
    | otherwise -> Nothing : parseBibTeX (Lazy.Text.dropWhile (/= '@') (Lazy.Text.drop 1 rest))

-- A field is its name, its value read and its value as written, to cite with.
entry :: A.Parser (Text, Text, [(Text, Text, Text)])
entry = do
  _ <- A.char '@'
  kind <- Text.toLower <$> A.takeWhile1 isAlpha
  key <- A.char '{' *> (Text.strip <$> A.takeTill (== ',')) <* A.char ','
  fields <- A.many' field
  A.skipSpace *> A.char '}' $> (kind, key, fields)
  where
    p $> x = p >> pure x

field :: A.Parser (Text, Text, Text)
field = do
  A.skipSpace
  name <- Text.toLower <$> A.takeWhile1 (\c -> isAlphaNum c || c == '_' || c == '-')
  A.skipSpace *> A.char '=' *> A.skipSpace
  -- Parts can be concatenated, e.g. month = "16--21" # aug for a date range.
  (raw, parts) <- A.match (part `A.sepBy1` (A.skipSpace *> A.char '#' <* A.skipSpace))
  A.skipSpace *> A.option ',' (A.char ',') >> pure (name, Text.unwords parts, raw)
  where
    part = quoted <|> braced <|> A.takeWhile1 isAlphaNum
    quoted = A.char '"' *> balanced '"' <* A.char '"'
    braced = A.char '{' *> balanced '}' <* A.char '}'
    -- Braces nest inside values, so the closing delimiter only counts outside them.
    balanced close = A.scan (0 :: Int) $ \depth c -> case c of
      '{' -> Just (depth + 1)
      '}' | depth > 0 -> Just (depth - 1)
      _ | c == close && depth == 0 -> Nothing
      _ -> Just depth

paper :: Text -> Text -> [(Text, Text, Text)] -> Maybe AnthologyPaper
paper kind key entryFields = do
  url <- get "url"
  aclId <- parseAclId (Text.dropWhileEnd (== '/') (snd (Text.breakOnEnd "aclanthology.org/" url)))
  title <- fromLatex <$> get "title"
  year <- readMaybe . Text.unpack =<< get "year"
  let month = get "month" >>= monthNumber
  pure
    AnthologyPaper
      { aclId,
        -- DOIs are case-insensitive, and OpenAlex reports them in lower case.
        doi = Text.toLower <$> get "doi",
        title,
        abstract = mfilter' (fromLatex <$> get "abstract"),
        authors = maybe [] authorNames (get "author"),
        venue = fromLatex <$> (get "booktitle" <|> get "journal"),
        publishedOn = fromGregorian year (maybe 1 id month) 1,
        precision = if isNothing month then YearPrecision else MonthPrecision,
        bibtex = "@" <> kind <> "{" <> key <> Text.concat [",\n    " <> name <> " = " <> raw | (name, _, raw) <- entryFields, name /= "abstract"] <> "\n}"
      }
  where
    fields = [(name, value) | (name, value, _) <- entryFields]
    get name = lookup name fields
    mfilter' = \case
      Just t | not (Text.null t) -> Just t
      _ -> Nothing

-- "Last, First and Other, Name" with arbitrary whitespace around the "and"s.
authorNames :: Text -> [Text]
authorNames = mapMaybe name . Text.splitOn " and " . Text.unwords . Text.words
  where
    name raw = case Text.breakOn "," raw of
      (lastName, rest)
        | not (Text.null rest) -> nonEmpty (fromLatex (Text.drop 1 rest <> " " <> lastName))
        | otherwise -> nonEmpty (fromLatex raw)
    nonEmpty t = if Text.null t then Nothing else Just t

-- The month is a macro like oct, possibly next to a day range ("16--21" # aug).
monthNumber :: Text -> Maybe Int
monthNumber raw = listToMaybe (mapMaybe month (Text.words raw))
  where
    month word
      | Text.all isDigit word, Just n <- readMaybe (Text.unpack word), n >= 1, n <= 12, Text.length word <= 2 && Text.length raw <= 2 = Just n
      | otherwise = lookup (Text.map toLower (Text.take 3 word)) (zip ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"] [1 ..])
