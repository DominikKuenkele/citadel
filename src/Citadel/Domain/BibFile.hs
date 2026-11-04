-- Reading BibTeX as JabRef, the Anthology and others write it.
module Citadel.Domain.BibFile
  ( BibEntry (..),
    Item (..),
    entryParser,
    parseBibFile,
    fieldValue,
    withoutFields,
    authorNames,
    monthNumber,
    jabrefGroups,
  )
where

import Citadel.Domain.Latex (fromLatex)
import Control.Applicative ((<|>))
import Data.Attoparsec.Text qualified as A
import Data.Char (isAlpha, isAlphaNum, isDigit, toLower)
import Data.Maybe (listToMaybe, mapMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Text.Read (readMaybe)

-- A field is its name, its value read and its value as written, to cite with.
data BibEntry = BibEntry
  { kind :: Text,
    key :: Text,
    fields :: [(Text, Text, Text)],
    -- The entry exactly as it was written.
    written :: Text
  }
  deriving stock (Eq, Show)

-- @string and @preamble are skipped; @comment is kept, as JabRef keeps its groups there.
data Item = Entry BibEntry | Comment Text | Unreadable Text
  deriving stock (Eq, Show)

fieldValue :: Text -> BibEntry -> Maybe Text
fieldValue name e = listToMaybe [value | (n, value, _) <- e.fields, n == name, not (Text.null (Text.strip value))]

-- The entry without the named fields; one with none of them stays exactly as written.
withoutFields :: [Text] -> BibEntry -> Text
withoutFields names e
  | all (\(name, _, _) -> name `notElem` names) e.fields = e.written
  | otherwise = "@" <> e.kind <> "{" <> e.key <> Text.concat [",\n    " <> name <> " = " <> raw | (name, _, raw) <- e.fields, name `notElem` names] <> "\n}"

-- Text outside entries, like JabRef's "% Encoding" line, is ignored. An entry that can't be
-- read is reported by what it starts with, and reading goes on with the next one.
parseBibFile :: Text -> [Item]
parseBibFile input = case Text.breakOn "@" input of
  (_, rest)
    | Text.null rest -> []
    | otherwise -> case A.parse item rest of
        A.Done remaining parsed -> maybe id (:) parsed (parseBibFile remaining)
        A.Partial continue -> case continue "" of
          A.Done remaining parsed -> maybe id (:) parsed (parseBibFile remaining)
          _ -> Unreadable (start rest) : parseBibFile (Text.drop 1 rest)
        A.Fail {} -> Unreadable (start rest) : parseBibFile (Text.drop 1 rest)
  where
    start = Text.take 60 . Text.takeWhile (/= '\n')
    item = do
      _ <- A.char '@'
      kind <- Text.toLower <$> A.takeWhile1 isAlpha
      A.skipSpace
      case kind of
        "comment" -> Just . Comment <$> (A.char '{' *> balanced '}' <* A.char '}')
        _ | kind `elem` ["string", "preamble"] -> Nothing <$ (A.char '{' *> balanced '}' <* A.char '}')
        _ -> Just . Entry <$> body kind

-- One entry, from its "@".
entryParser :: A.Parser BibEntry
entryParser = do
  _ <- A.char '@'
  kind <- Text.toLower <$> A.takeWhile1 isAlpha
  A.skipSpace
  body kind

-- Written with braces, or with parentheses as BibTeX allows too.
body :: Text -> A.Parser BibEntry
body kind = do
  (rest, (key, fields)) <- A.match $ do
    close <- ('}' <$ A.char '{') <|> (')' <$ A.char '(')
    key <- Text.strip <$> A.takeTill (== ',') <* A.char ','
    fields <- A.many' field
    A.skipSpace *> A.char close >> pure (key, fields)
  pure BibEntry {kind, key, fields, written = "@" <> kind <> rest}

field :: A.Parser (Text, Text, Text)
field = do
  A.skipSpace
  name <- Text.toLower <$> A.takeWhile1 (\c -> isAlphaNum c || c `elem` ("_-:." :: String))
  A.skipSpace *> A.char '=' *> A.skipSpace
  -- Parts can be concatenated, e.g. month = "16--21" # aug for a date range.
  (raw, parts) <- A.match (part `A.sepBy1` (A.skipSpace *> A.char '#' <* A.skipSpace))
  A.skipSpace *> A.option ',' (A.char ',') >> pure (name, Text.unwords parts, raw)
  where
    -- A bare part is a number or a macro, like acl_pub or conf-x.
    part = quoted <|> braced <|> A.takeWhile1 (\c -> isAlphaNum c || c `elem` ("_-:." :: String))
    quoted = A.char '"' *> balanced '"' <* A.char '"'
    braced = A.char '{' *> balanced '}' <* A.char '}'

-- Braces nest inside values, so the closing delimiter only counts outside them.
balanced :: Char -> A.Parser Text
balanced close = A.scan (0 :: Int) $ \depth c -> case c of
  '{' -> Just (depth + 1)
  '}' | depth > 0 -> Just (depth - 1)
  _ | c == close && depth == 0 -> Nothing
  _ -> Just depth

-- "Last, First and Other, Name" with arbitrary whitespace around the "and"s.
authorNames :: Text -> [Text]
authorNames = mapMaybe name . Text.splitOn " and " . Text.unwords . Text.words
  where
    name raw = case Text.breakOn "," raw of
      (lastName, rest)
        | not (Text.null rest) -> nonEmpty (fromLatex (Text.drop 1 rest <> " " <> lastName))
        | otherwise -> nonEmpty (fromLatex raw)
    nonEmpty t = if Text.null (Text.strip t) then Nothing else Just (Text.strip t)

-- The month is a macro like oct, possibly next to a day range ("16--21" # aug).
monthNumber :: Text -> Maybe Int
monthNumber raw = listToMaybe (mapMaybe month (Text.words raw))
  where
    month word
      | Text.all isDigit word, Just n <- readMaybe (Text.unpack word), n >= 1, n <= 12, Text.length word <= 2 && Text.length raw <= 2 = Just n
      | otherwise = lookup (Text.map toLower (Text.take 3 word)) (zip ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"] [1 ..])

-- JabRef's group tree from its "jabref-meta: grouping:" comment, as each group's depth (1 for
-- the top level) and name, in order. A line reads "2 StaticGroup:Related work\;0\;1\;...;",
-- the group's settings following its name, each after an escaped ";".
jabrefGroups :: Text -> [(Int, Text)]
jabrefGroups comment = case Text.breakOn "grouping:" comment of
  (_, rest)
    | Text.null rest -> []
    | otherwise -> mapMaybe group (Text.lines (Text.drop 9 rest))
  where
    group line = do
      let (depth, afterDepth) = Text.breakOn " " (Text.strip line)
      n <- readMaybe (Text.unpack depth)
      let (kind, afterKind) = Text.breakOn ":" (Text.strip afterDepth)
          name = Text.strip (Text.replace "\\\\" "\\" (fst (Text.breakOn "\\;" (Text.drop 1 afterKind))))
      if n > (0 :: Int) && kind `elem` ["StaticGroup", "ExplicitGroup"] && not (Text.null name) then Just (n, name) else Nothing
