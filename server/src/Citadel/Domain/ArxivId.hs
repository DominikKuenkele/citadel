module Citadel.Domain.ArxivId (ArxivId, parseArxivId, arxivIdText) where

import Data.Char (isAsciiLower, isAsciiUpper, isDigit)
import Data.Text (Text)
import Data.Text qualified as Text

newtype ArxivId = ArxivId Text
  deriving stock (Eq, Ord, Show)

-- Accepts the YYMM.NNNNN scheme used since 2007 and the older archive/YYMMNNN one
-- (e.g. cmp-lg/9710001). Versions are dropped because a paper is tracked across
-- all of its revisions.
parseArxivId :: Text -> Maybe ArxivId
parseArxivId raw
  | modern base || legacy base = Just (ArxivId base)
  | otherwise = Nothing
  where
    base = stripVersion (Text.strip raw)

arxivIdText :: ArxivId -> Text
arxivIdText (ArxivId t) = t

modern :: Text -> Bool
modern t = case Text.splitOn "." t of
  [yymm, number] -> Text.length yymm == 4 && Text.length number `elem` [4, 5] && allDigits yymm && allDigits number
  _ -> False

legacy :: Text -> Bool
legacy t = case Text.splitOn "/" t of
  [archive, number] -> Text.length number == 7 && allDigits number && validArchive archive
  _ -> False
  where
    validArchive archive = case Text.splitOn "." archive of
      [name] -> validName name
      [name, subject] -> validName name && not (Text.null subject) && Text.all isAsciiUpper subject
      _ -> False
    validName name = not (Text.null name) && Text.all (\c -> isAsciiLower c || c == '-') name

stripVersion :: Text -> Text
stripVersion t = case Text.breakOnEnd "v" t of
  (prefix, version)
    | not (Text.null prefix),
      allDigits version ->
        Text.dropEnd 1 prefix
  _ -> t

allDigits :: Text -> Bool
allDigits t = not (Text.null t) && Text.all isDigit t
