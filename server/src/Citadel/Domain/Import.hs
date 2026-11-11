module Citadel.Domain.Import
  ( ImportedPaper (..),
    importedPaper,
    mergeInto,
  )
where

import Citadel.Domain.AclId (AclId, parseAclId)
import Citadel.Domain.ArxivId (ArxivId, parseArxivId)
import Citadel.Domain.BibFile (BibEntry (..), authorNames, fieldValue, monthNumber, withoutFields)
import Citadel.Domain.Latex (fromLatex)
import Citadel.Domain.Library (ReadStatus (..))
import Citadel.Domain.Paper (DatePrecision (..), parseDoi)
import Control.Applicative ((<|>))
import Data.Char (isDigit)
import Data.Int (Int64)
import Data.Maybe (isJust, listToMaybe, mapMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (Day, fromGregorian)
import Text.Read (readMaybe)

data ImportedPaper = ImportedPaper
  { key :: Text,
    written :: Text,
    title :: Text,
    authors :: [Text],
    abstract :: Maybe Text,
    venue :: Maybe Text,
    publishedOn :: Day,
    precision :: DatePrecision,
    aclId :: Maybe AclId,
    arxivId :: Maybe ArxivId,
    doi :: Maybe Text,
    status :: Maybe ReadStatus,
    starred :: Bool,
    groups :: [Text]
  }
  deriving stock (Eq, Show)

importedPaper :: BibEntry -> Maybe ImportedPaper
importedPaper e = do
  title <- clean <$> get "title"
  year <- (get "year" <|> (Text.take 4 <$> get "date")) >>= readMaybe . Text.unpack . Text.filter isDigit
  let month = (get "month" >>= monthNumber) <|> (get "date" >>= dateMonth)
      doi = (parseDoi =<< get "doi") <|> (parseDoi =<< get "url")
  pure
    ImportedPaper
      { key = e.key,
        -- JabRef's file field points to files on someone's computer, not something to cite.
        written = withoutFields ["file"] e,
        title,
        authors = maybe [] authorNames (get "author"),
        abstract = clean <$> get "abstract",
        venue = clean <$> (get "booktitle" <|> get "journal"),
        publishedOn = fromGregorian year (maybe 1 id month) 1,
        precision = if isJust month then MonthPrecision else YearPrecision,
        -- Old Anthology ids are upper case (P19-1001), so they are read from the DOI as written.
        aclId = listToMaybe (mapMaybe (>>= anthologyId) [get "url", get "doi"]),
        arxivId = listToMaybe (mapMaybe (>>= arxivFrom) [eprint, get "url", doi, get "journal", get "note", get "howpublished"]),
        doi,
        status = get "readstatus" >>= \s -> if Text.toLower s `elem` ["read", "skimmed"] then Just HaveRead else Nothing,
        starred = maybe False ((`elem` ["rank4", "rank5"]) . Text.toLower) (get "ranking"),
        groups = maybe [] (filter (not . Text.null) . map Text.strip . Text.splitOn ",") (get "groups")
      }
  where
    get name = fieldValue name e
    clean = Text.unwords . Text.words . Text.filter (`notElem` ("{}" :: String)) . fromLatex
    eprint = case Text.toLower <$> (get "archiveprefix" <|> get "eprinttype") of
      Just "arxiv" -> get "eprint"
      _ -> Nothing
    dateMonth date = case Text.splitOn "-" date of
      _ : m : _ -> readMaybe (Text.unpack m)
      _ -> Nothing

mergeInto :: [(Int64, Bool, Bool)] -> Maybe (Int64, [Int64])
mergeInto papers = case ([p | (p, True, _) <- papers], papers) of
  (kept : _, _) -> Just (kept, [p | (p, False, _) <- papers])
  ([], (first, _, _) : _) -> Just (first, [])
  ([], []) -> Nothing

anthologyId :: Text -> Maybe AclId
anthologyId raw = case Text.breakOn "aclanthology.org/" raw of
  (_, rest) | not (Text.null rest) -> parseAclId (Text.dropWhileEnd (== '/') (stripPdf (Text.drop 17 rest)))
  _ -> parseAclId . Text.drop 12 =<< (if Text.toLower (Text.take 12 (Text.strip raw)) == "10.18653/v1/" then Just (Text.strip raw) else Nothing)
  where
    stripPdf t = maybe t id (Text.stripSuffix ".pdf" t)

arxivFrom :: Text -> Maybe ArxivId
arxivFrom raw = listToMaybe (mapMaybe (>>= candidate) [after "arxiv.org/abs/", after "arxiv.org/pdf/", after "10.48550/arxiv.", after "arxiv:", Just lowered])
  where
    lowered = Text.toLower (Text.strip raw)
    after marker = case Text.breakOn marker lowered of
      (_, rest) | not (Text.null rest) -> Just (Text.drop (Text.length marker) rest)
      _ -> Nothing
    candidate t = parseArxivId (Text.takeWhile (\c -> c `notElem` (" ,;}\"" :: String)) (Text.strip t))
