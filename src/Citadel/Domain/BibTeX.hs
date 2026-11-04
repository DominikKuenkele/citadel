module Citadel.Domain.BibTeX
  ( CitedPaper (..),
    Source (..),
    sourceOf,
    settled,
    entryFor,
    provisionalEntry,
    keyCandidates,
    uniqueKey,
  )
where

import Data.Char (GeneralCategory (NonSpacingMark), generalCategory, isAsciiLower, isDigit, toLower)
import Data.List (find)
import Data.Maybe (fromMaybe, isJust, isNothing)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Normalize (NormalizationMode (NFD), normalize)

-- What Citadel knows of a paper to cite it.
data CitedPaper = CitedPaper
  { -- The user's own entry, if they imported one.
    importedBibtex :: Maybe Text,
    aclId :: Maybe Text,
    aclBibtex :: Maybe Text,
    arxivId :: Maybe Text,
    title :: Text,
    authors :: [Text],
    year :: Integer,
    venue :: Maybe Text,
    doi :: Maybe Text
  }
  deriving stock (Eq, Show)

-- Where a paper's entry comes from, by preference: the user's own imported entry, the
-- Anthology's, arXiv's form for preprints, or else one built from what Citadel knows.
sourceOf :: CitedPaper -> Source
sourceOf p = case p.importedBibtex of
  Just written -> FromImport written
  Nothing -> published p

published :: CitedPaper -> Source
published p = case (p.aclBibtex, p.arxivId) of
  (Just written, _) -> FromAnthology written
  (Nothing, Just arxiv) -> FromArxiv {arxivId = arxiv, title = p.title, authors = p.authors, year = p.year}
  (Nothing, Nothing) -> FromOwnData {title = p.title, authors = p.authors, year = p.year, venue = p.venue, doi = p.doi}

-- An Anthology paper whose entry isn't imported yet would get a key other than the
-- Anthology's, so its key isn't kept until the entry is there.
settled :: CitedPaper -> Bool
settled p = isJust p.importedBibtex || isNothing p.aclId || isJust p.aclBibtex

-- An entry under a key that may still change.
provisionalEntry :: Text -> Source -> Text
provisionalEntry key source = "% The Anthology's entry isn't imported yet; this key may still change.\n" <> entryFor key source

data Source
  = FromImport Text
  | FromAnthology Text
  | FromArxiv {arxivId :: Text, title :: Text, authors :: [Text], year :: Integer}
  | FromOwnData {title :: Text, authors :: [Text], year :: Integer, venue :: Maybe Text, doi :: Maybe Text}
  deriving stock (Eq, Show)

-- The entry under the paper's citation key.
entryFor :: Text -> Source -> Text
entryFor key = \case
  FromImport written -> withKey key written
  FromAnthology written -> withKey key written
  FromArxiv {arxivId, title, authors, year} ->
    entry
      "misc"
      key
      [ ("title", title),
        ("author", names authors),
        ("year", showText year),
        ("eprint", arxivId),
        ("archivePrefix", "arXiv"),
        ("url", "https://arxiv.org/abs/" <> arxivId)
      ]
  FromOwnData {title, authors, year, venue, doi} ->
    "% Built by Citadel from what it knows of the paper; check it before citing.\n"
      <> entry "misc" key ([("title", title), ("author", names authors), ("year", showText year)] <> [("note", v) | Just v <- [venue]] <> [("doi", d) | Just d <- [doi]])
  where
    names = Text.intercalate " and "

entry :: Text -> Text -> [(Text, Text)] -> Text
entry kind key fields =
  "@" <> kind <> "{" <> key <> ",\n" <> Text.intercalate ",\n" ["    " <> name <> " = {" <> written name value <> "}" | (name, value) <- fields] <> "\n}"
  where
    -- Identifiers and links are taken as they are; an escaped underscore breaks a DOI.
    written name = if name `elem` ["doi", "eprint", "url"] then id else escape

-- Citadel keeps text readable rather than as LaTeX, so the characters LaTeX reserves are
-- escaped again; braces only survive when they pair up.
escape :: Text -> Text
escape value = Text.concatMap special (if balanced then value else Text.filter (`notElem` ("{}" :: String)) value)
  where
    special c
      | c `elem` ("&%#_" :: String) = Text.pack ['\\', c]
      | otherwise = Text.singleton c
    balanced = go (0 :: Int) (Text.unpack value)
    go depth = \case
      [] -> depth == 0
      '{' : rest -> go (depth + 1) rest
      '}' : rest -> depth > 0 && go (depth - 1) rest
      _ : rest -> go depth rest

-- An entry written as "@kind{key, ..." under another key.
withKey :: Text -> Text -> Text
withKey key written =
  let (kind, rest) = Text.breakOn "{" written
   in kind <> "{" <> key <> snd (Text.breakOn "," rest)

-- Keys in the Anthology's style, from the most general to the most specific: the authors'
-- last names (two at most, or the first and "etal"), the year, and the title's first
-- words that say something. The Anthology's own key, where there is one, comes first.
keyCandidates :: Source -> [Text]
keyCandidates source = case source of
  FromImport written -> [officialKey written]
  FromAnthology written -> [officialKey written]
  FromArxiv {title, authors, year} -> generated title authors year
  FromOwnData {title, authors, year} -> generated title authors year
  where
    officialKey = Text.strip . fst . Text.breakOn "," . Text.drop 1 . snd . Text.breakOn "{"
    generated title authors year =
      [Text.intercalate "-" (people authors <> [showText year] <> take n (titleWords title)) | n <- [1 .. max 1 (length (titleWords title))]]
    people authors = case filter (not . Text.null) (map (ascii . lastWord) authors) of
      [] -> ["anonymous"]
      [one] -> [one]
      [one, two] -> [one, two]
      first : _ -> [first, "etal"]
    lastWord = fromMaybe "" . lastMaybe . Text.words
    lastMaybe xs = if null xs then Nothing else Just (last xs)
    titleWords = filter (`notElem` stopwords) . filter (not . Text.null) . map ascii . Text.words . Text.map (\c -> if c == '-' then ' ' else c)

-- The first candidate the user has no paper under yet, or else the most specific one
-- numbered.
uniqueKey :: Set Text -> [Text] -> Text
uniqueKey taken candidates = case find (`Set.notMember` taken) candidates of
  Just key -> key
  Nothing -> fromMaybe base (find (`Set.notMember` taken) [base <> "-" <> showText n | n <- [2 :: Int ..]])
  where
    base = if null candidates then "paper" else last candidates

-- Lower-case letters and digits, with accents dropped and a few letters spelled out.
ascii :: Text -> Text
ascii = Text.filter (\c -> isAsciiLower c || isDigit c) . Text.concatMap spell . Text.filter ((/= NonSpacingMark) . generalCategory) . normalize NFD . Text.map toLower
  where
    spell c = fromMaybe (Text.singleton c) (lookup c [('ß', "ss"), ('ø', "o"), ('æ', "ae"), ('œ', "oe"), ('ł', "l"), ('đ', "d"), ('ı', "i"), ('þ', "th")])

stopwords :: [Text]
stopwords = ["a", "an", "the", "on", "in", "of", "for", "and", "to", "with", "from", "at", "by", "as", "is", "are", "via", "its", "or"]

showText :: (Show a) => a -> Text
showText = Text.pack . show
