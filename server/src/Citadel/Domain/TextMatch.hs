-- How well a paper matches a word search, from its title and authors alone: the database
-- only returns papers that have every word somewhere in their title, abstract or authors,
-- so a word found in neither of the first two is in the abstract (or, for a search of
-- PDFs, in the PDF). Mirrored offline by the apps' library (client/src/lib/library/local).
module Citadel.Domain.TextMatch (queryWords, matchScore) where

import Data.Char (isAlphaNum)
import Data.List (tails)
import Data.Text (Text)
import Data.Text qualified as Text

-- Split as Postgres's paper_search_query splits a query: lowercased, at every character
-- that is neither a letter nor a digit. Each word matches as a prefix.
queryWords :: Text -> [Text]
queryWords = filter (not . Text.null) . Text.split (not . isAlphaNum) . Text.toLower

-- The words in order in the title count extra, so typing (part of) a title puts its paper
-- first.
matchScore :: [Text] -> Text -> Text -> Double
matchScore [] _ _ = 0
matchScore query titleWords authorWords = 0.8 * sum (map wordScore query) / fromIntegral (length query) + (if inOrder then 0.2 else 0)
  where
    title = queryWords titleWords
    authors = queryWords authorWords
    wordScore w
      | w `elem` title = 1
      | any (w `Text.isPrefixOf`) title = 0.75
      | w `elem` authors = 0.8
      | any (w `Text.isPrefixOf`) authors = 0.6
      | otherwise = 0.25
    inOrder = any (\rest -> and (zipWith Text.isPrefixOf query rest) && length query <= length rest) (tails title)
