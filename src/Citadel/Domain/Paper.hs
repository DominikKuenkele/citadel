module Citadel.Domain.Paper
  ( ArxivPaper (..),
    AnthologyPaper (..),
    VenuePaper (..),
    DatePrecision (..),
    PaperIds (..),
    semanticScholarRef,
    PaperRef (..),
    parsePaperRef,
    Enrichment (..),
    Citations (..),
    StoredPaper (..),
    weightedHIndex,
  )
where

import Citadel.Domain.AclId (AclId, aclIdText, parseAclId)
import Citadel.Domain.ArxivId (ArxivId, arxivIdText, parseArxivId)
import Control.Applicative ((<|>))
import Data.Int (Int32, Int64)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (Day)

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
  deriving stock (Eq, Show)

-- `publishedOn` is the first day of the known month or year, see `precision`.
data AnthologyPaper = AnthologyPaper
  { aclId :: AclId,
    title :: Text,
    abstract :: Maybe Text,
    authors :: [Text],
    venue :: Maybe Text,
    publishedOn :: Day,
    precision :: DatePrecision
  }
  deriving stock (Eq, Show)

-- A paper found through Semantic Scholar's venue search; it may also be on arXiv or in
-- the Anthology, which is how it is matched against papers already stored.
data VenuePaper = VenuePaper
  { corpusId :: Int64,
    arxivId :: Maybe ArxivId,
    aclId :: Maybe AclId,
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

-- Semantic Scholar resolves all three; the source ids come first because the corpus id
-- is only known after a first lookup.
semanticScholarRef :: PaperIds -> Maybe Text
semanticScholarRef ids
  | Just a <- ids.arxivId = Just ("ARXIV:" <> arxivIdText a)
  | Just a <- ids.aclId = Just ("ACL:" <> aclIdText a)
  | Just c <- ids.corpusId = Just ("CorpusId:" <> Text.pack (show c))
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
    tldr :: Maybe Text,
    venue :: Maybe Text,
    citationCount :: Int32,
    embedding :: Maybe [Float],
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
    tldr :: Maybe Text,
    citationCount :: Maybe Int32,
    publishedOn :: Day,
    datePrecision :: DatePrecision,
    authorHIndexes :: [Maybe Int32]
  }
  deriving stock (Eq, Show)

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
