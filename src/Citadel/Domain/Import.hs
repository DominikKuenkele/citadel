-- What an imported BibTeX entry says about its paper, read by fixed rules only: a paper is
-- recognised by its Anthology id, arXiv id or DOI, never by its title or authors.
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
import Citadel.Domain.Paper (DatePrecision (..))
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
    -- JabRef's marks: its read status, its ranking (4 or 5 stars star it), its groups by
    -- name and its comment.
    status :: Maybe ReadStatus,
    starred :: Bool,
    groups :: [Text],
    note :: Maybe Text
  }
  deriving stock (Eq, Show)

-- Nothing for an entry without a title or a year, which can't be a paper.
importedPaper :: BibEntry -> Maybe ImportedPaper
importedPaper e = do
  title <- clean <$> get "title"
  year <- (get "year" <|> (Text.take 4 <$> get "date")) >>= readMaybe . Text.unpack . Text.filter isDigit
  let month = (get "month" >>= monthNumber) <|> (get "date" >>= dateMonth)
      writtenDoi = get "doi" <|> (get "url" >>= Text.stripPrefix "https://doi.org/" . Text.strip)
      doi = normalDoi =<< writtenDoi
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
        aclId = listToMaybe (mapMaybe (>>= anthologyId) [get "url", writtenDoi]),
        arxivId = listToMaybe (mapMaybe (>>= arxivFrom) [eprint, get "url", doi, get "journal", get "note", get "howpublished"]),
        doi,
        status = get "readstatus" >>= \s -> if Text.toLower s `elem` ["read", "skimmed"] then Just HaveRead else Nothing,
        starred = maybe False ((`elem` ["rank4", "rank5"]) . Text.toLower) (get "ranking"),
        groups = maybe [] (filter (not . Text.null) . map Text.strip . Text.splitOn ",") (get "groups"),
        note = get "comment"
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

-- When an entry's identifiers point to several papers, they are one. Like duplicates found
-- otherwise, those without an arXiv id merge into the one with it; without one, the entry
-- joins the first and nothing merges.
mergeInto :: [(Int64, Bool, Bool)] -> Maybe (Int64, [Int64])
mergeInto papers = case ([p | (p, True, _) <- papers], papers) of
  (kept : _, _) -> Just (kept, [p | (p, False, _) <- papers])
  ([], (first, _, _) : _) -> Just (first, [])
  ([], []) -> Nothing

normalDoi :: Text -> Maybe Text
normalDoi raw = let doi = Text.toLower (Text.strip raw) in if "10." `Text.isPrefixOf` doi then Just doi else Nothing

-- From an Anthology link, or an ACL DOI, 10.18653/v1/<id>.
anthologyId :: Text -> Maybe AclId
anthologyId raw = case Text.breakOn "aclanthology.org/" raw of
  (_, rest) | not (Text.null rest) -> parseAclId (Text.dropWhileEnd (== '/') (stripPdf (Text.drop 17 rest)))
  _ -> parseAclId . Text.drop 12 =<< (if Text.toLower (Text.take 12 (Text.strip raw)) == "10.18653/v1/" then Just (Text.strip raw) else Nothing)
  where
    stripPdf t = maybe t id (Text.stripSuffix ".pdf" t)

-- From an arXiv link, an arXiv DOI (10.48550/arXiv.<id>), a mention like "arXiv:2601.08892",
-- or an eprint field; a version (v2) is dropped.
arxivFrom :: Text -> Maybe ArxivId
arxivFrom raw = listToMaybe (mapMaybe (>>= candidate) [after "arxiv.org/abs/", after "arxiv.org/pdf/", after "10.48550/arxiv.", after "arxiv:", Just lowered])
  where
    lowered = Text.toLower (Text.strip raw)
    after marker = case Text.breakOn marker lowered of
      (_, rest) | not (Text.null rest) -> Just (Text.drop (Text.length marker) rest)
      _ -> Nothing
    candidate t = parseArxivId (Text.takeWhile (\c -> c `notElem` (" ,;}\"" :: String)) (Text.strip t))
