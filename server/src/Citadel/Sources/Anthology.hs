module Citadel.Sources.Anthology (Snapshot (..), fetchIfChanged, parseBibTeX) where

import Citadel.Domain.AclId (parseAclId)
import Citadel.Domain.BibFile (BibEntry (..), authorNames, entryParser, fieldValue, monthNumber, withoutFields)
import Citadel.Domain.Latex (fromLatex)
import Citadel.Domain.Paper (AnthologyPaper (..), DatePrecision (..))
import Citadel.Sources.Http (Endpoint (..), sendConditional)
import Citadel.Telemetry (traced)
import Codec.Compression.GZip qualified as GZip
import Control.Applicative ((<|>))
import Data.Attoparsec.Text qualified as A
import Data.Attoparsec.Text.Lazy qualified as Lazy
import Data.ByteString (ByteString)
import Data.Maybe (isNothing)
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
parseBibTeX input = case Lazy.parse (A.skipSpace *> entryParser) input of
  Lazy.Done rest parsed
    | parsed.kind `elem` ["inproceedings", "article"] -> paper parsed : parseBibTeX rest
    | otherwise -> parseBibTeX rest
  Lazy.Fail rest _ _
    | Lazy.Text.null (Lazy.Text.strip rest) -> []
    | otherwise -> Nothing : parseBibTeX (Lazy.Text.dropWhile (/= '@') (Lazy.Text.drop 1 rest))

paper :: BibEntry -> Maybe AnthologyPaper
paper parsed = do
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
        abstract = fromLatex <$> get "abstract",
        authors = maybe [] authorNames (get "author"),
        venue = fromLatex <$> (get "booktitle" <|> get "journal"),
        publishedOn = fromGregorian year (maybe 1 id month) 1,
        precision = if isNothing month then YearPrecision else MonthPrecision,
        bibtex = withoutFields ["abstract"] parsed
      }
  where
    get name = fieldValue name parsed
