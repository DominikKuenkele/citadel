module Citadel.Domain.ArxivId (ArxivId, parseArxivId, arxivIdText) where

import Data.Char (isDigit)
import Data.Text (Text)
import Data.Text qualified as Text

newtype ArxivId = ArxivId Text
  deriving stock (Eq, Ord, Show)

-- Only the YYMM.NNNNN scheme is accepted: it has been the only one since 2007,
-- and papers older than that are out of scope. Versions are dropped because a
-- paper is tracked across all of its revisions.
parseArxivId :: Text -> Maybe ArxivId
parseArxivId raw = case Text.splitOn "." base of
  [yymm, number]
    | Text.length yymm == 4,
      Text.length number `elem` [4, 5],
      allDigits yymm,
      allDigits number ->
        Just (ArxivId base)
  _ -> Nothing
  where
    base = stripVersion (Text.strip raw)

arxivIdText :: ArxivId -> Text
arxivIdText (ArxivId t) = t

stripVersion :: Text -> Text
stripVersion t = case Text.breakOnEnd "v" t of
  (prefix, version)
    | not (Text.null prefix),
      allDigits version ->
        Text.dropEnd 1 prefix
  _ -> t

allDigits :: Text -> Bool
allDigits t = not (Text.null t) && Text.all isDigit t
