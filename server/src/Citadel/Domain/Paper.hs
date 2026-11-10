module Citadel.Domain.Paper
  ( ArxivPaper (..),
    AnthologyPaper (..),
    VenuePaper (..),
    DatePrecision (..),
    PaperIds (..),
    semanticScholarRef,
    PaperRef (..),
    parsePaperRef,
    parseDoi,
    Enrichment (..),
    Citations (..),
    StoredPaper (..),
    weightedHIndex,
    Reported (..),
    Derived (..),
    derive,
  )
where

import Citadel.Domain.AclId (AclId, aclIdText, parseAclId)
import Citadel.Domain.ArxivId (ArxivId, arxivIdText, parseArxivId)
import Citadel.Domain.Venue qualified as Venue
import Control.Applicative ((<|>))
import Control.Monad (mfilter)
import Data.Int (Int32, Int64)
import Data.Maybe (fromMaybe, listToMaybe, mapMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (Day)
import GHC.Generics (Generic)

data ArxivPaper = ArxivPaper
  { arxivId :: ArxivId,
    title :: Text,
    abstract :: Text,
    authors :: [Text],
    comment :: Maybe Text,
    publishedOn :: Day
  }
  deriving stock (Eq, Show)

-- The Anthology often knows only the month or the year a paper appeared.
data DatePrecision = DayPrecision | MonthPrecision | YearPrecision
  deriving stock (Eq, Show, Generic)

-- `publishedOn` is the first day of the known month or year, see `precision`.
data AnthologyPaper = AnthologyPaper
  { aclId :: AclId,
    doi :: Maybe Text,
    title :: Text,
    abstract :: Maybe Text,
    authors :: [Text],
    venue :: Maybe Text,
    publishedOn :: Day,
    precision :: DatePrecision,
    -- The entry as the Anthology publishes it, for citing, without the abstract.
    bibtex :: Text
  }
  deriving stock (Eq, Show)

-- A paper found through Semantic Scholar's venue search; it may also be on arXiv or in
-- the Anthology, which is how it is matched against papers already stored.
data VenuePaper = VenuePaper
  { corpusId :: Int64,
    arxivId :: Maybe ArxivId,
    aclId :: Maybe AclId,
    doi :: Maybe Text,
    title :: Text,
    abstract :: Maybe Text,
    authors :: [Text],
    venue :: Text,
    publishedOn :: Day,
    precision :: DatePrecision
  }
  deriving stock (Eq, Show)

-- Every paper has at least one of these; a paper on arXiv and in the Anthology has both.
data PaperIds = PaperIds
  { arxivId :: Maybe ArxivId,
    aclId :: Maybe AclId,
    corpusId :: Maybe Int64
  }
  deriving stock (Eq, Show)

-- Semantic Scholar's own corpus id comes first once a lookup found it, since it resolves
-- whichever id the paper was found by (an Anthology paper S2 only knows by its DOI, say);
-- before that, the source ids.
semanticScholarRef :: PaperIds -> Maybe Text
semanticScholarRef ids
  | Just c <- ids.corpusId = Just ("CorpusId:" <> Text.pack (show c))
  | Just a <- ids.arxivId = Just ("ARXIV:" <> arxivIdText a)
  | Just a <- ids.aclId = Just ("ACL:" <> aclIdText a)
  | otherwise = Nothing

-- A paper as someone refers to it: by its arXiv or Anthology id, or a link to either.
data PaperRef = ByArxiv ArxivId | ByAcl AclId
  deriving stock (Eq, Show)

-- arXiv comes first because the Anthology's id syntax would also accept an arXiv id.
parsePaperRef :: Text -> Maybe PaperRef
parsePaperRef raw = (ByArxiv <$> parseArxivId arxivPart) <|> (ByAcl <$> parseAclId aclPart)
  where
    t = Text.strip raw
    arxivPart = dropSuffix ".pdf" (after "arxiv.org/pdf/" (after "arxiv.org/abs/" (dropPrefix "arXiv:" t)))
    aclPart = dropSuffix ".pdf" (Text.dropWhileEnd (== '/') (after "aclanthology.org/" t))
    after marker text = case Text.breakOn marker text of
      (_, rest) | not (Text.null rest) -> Text.drop (Text.length marker) rest
      _ -> text
    dropPrefix prefix text = fromMaybe text (Text.stripPrefix prefix text)
    dropSuffix suffix text = fromMaybe text (Text.stripSuffix suffix text)

data Enrichment = Enrichment
  { corpusId :: Int64,
    -- The Anthology version Semantic Scholar knows the paper as, if any.
    aclId :: Maybe AclId,
    venue :: Maybe Text,
    citationCount :: Int32,
    authorHIndexes :: [Maybe Int32]
  }
  deriving stock (Eq, Show)

-- What changes about a paper after it was first enriched.
data Citations = Citations
  { citationCount :: Int32,
    venue :: Maybe Text,
    authorHIndexes :: [Maybe Int32]
  }
  deriving stock (Eq, Show)

data StoredPaper = StoredPaper
  { paperId :: Int64,
    ids :: PaperIds,
    title :: Text,
    abstract :: Text,
    authors :: [Text],
    comment :: Maybe Text,
    venue :: Maybe Text,
    citationCount :: Maybe Int32,
    publishedOn :: Day,
    datePrecision :: DatePrecision,
    authorHIndexes :: [Maybe Int32]
  }
  deriving stock (Eq, Show)

-- What one source reports about a paper's impact and venue.
data Reported = Reported
  { citations :: Maybe Int32,
    hIndexes :: Maybe [Maybe Int32],
    venueName :: Maybe Text,
    -- The source's stable id of the venue, where it has one besides the name.
    venueId :: Maybe Text
  }
  deriving stock (Eq, Show)

-- The values ranking uses, derived from both sources.
data Derived = Derived
  { citationCount :: Maybe Int32,
    authorHIndexes :: Maybe [Maybe Int32],
    authorReputation :: Maybe Double,
    venueKey :: Maybe Text
  }
  deriving stock (Eq, Show)

-- Each source misses some citing papers and sometimes splits one person into several
-- profiles, and both only ever lower a value, so the higher one wins: the higher citation
-- count, and per author position the higher h-index. Author lists of different lengths
-- don't line up by position; then Semantic Scholar's is used, or OpenAlex's if it has none.
-- An empty list counts as none.
derive :: Venue.Aliases -> Maybe AclId -> Maybe Text -> Reported -> Reported -> Derived
derive aliases aclId proceedings s2 oa =
  Derived
    { citationCount = higher s2.citations oa.citations,
      authorHIndexes = hIndexes,
      authorReputation = weightedHIndex <$> hIndexes,
      venueKey = Venue.venueKey aliases aclId proceedings s2.venueName oa.venueId oa.venueName
    }
  where
    hIndexes = case (nonEmpty s2.hIndexes, nonEmpty oa.hIndexes) of
      (Just a, Just b) | length a == length b -> Just (zipWith higher a b)
      (Just a, _) -> Just a
      (Nothing, b) -> b
    nonEmpty = \case
      Just [] -> Nothing
      list -> list
    higher a b = case (a, b) of
      (Just x, Just y) -> Just (max x y)
      _ -> maybe b Just a

-- Weighted like the old project: the first author counts most, the last (usually the
-- senior author) a bit less, everyone in between little. Unknown h-indexes count as 0.
weightedHIndex :: [Maybe Int32] -> Double
weightedHIndex [] = 0
weightedHIndex hIndexes =
  sum (zipWith (*) weights values) / sum weights
  where
    count = length hIndexes
    values = map (maybe 0 fromIntegral) hIndexes
    weights = [weightAt i | i <- [0 .. count - 1]]
    weightAt i
      | i == 0 = 1.0
      | i == count - 1 = 0.8
      | otherwise = 0.4

-- DOIs are case-insensitive, and sources write them as a link or with "doi:" in front, which
-- OpenAlex would take for a filter of its own. Only what starts with "10." is one.
parseDoi :: Text -> Maybe Text
parseDoi raw = mfilter ("10." `Text.isPrefixOf`) (Just (fromMaybe lower (listToMaybe (mapMaybe (`Text.stripPrefix` lower) prefixes))))
  where
    lower = Text.toLower (Text.strip raw)
    prefixes = ["https://doi.org/", "http://doi.org/", "https://dx.doi.org/", "http://dx.doi.org/", "doi:"]
