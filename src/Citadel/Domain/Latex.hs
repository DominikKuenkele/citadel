module Citadel.Domain.Latex (fromLatex) where

import Data.Char (isAlpha, isSpace)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Normalize (NormalizationMode (NFC), normalize)

-- Turns the LaTeX found in BibTeX titles, author names and abstracts into plain
-- Unicode, so names like {\v{Z}}elezn{\'y} display and match a search for "Železný".
-- Formatting commands keep their content; braces and math delimiters are dropped.
fromLatex :: Text -> Text
fromLatex = normalize NFC . Text.unwords . Text.words . Text.pack . go . Text.unpack
  where
    go = \case
      [] -> []
      '\\' : rest -> command rest
      '-' : '-' : '-' : rest -> '—' : go rest
      '-' : '-' : rest -> '–' : go rest
      '`' : '`' : rest -> '“' : go rest
      '\'' : '\'' : rest -> '”' : go rest
      '~' : rest -> ' ' : go rest
      c : rest
        | c `elem` ("{}$" :: String) -> go rest
        | otherwise -> c : go rest

    command = \case
      c : rest | c `elem` ("%&_#${}" :: String) -> c : go rest
      c : rest | Just mark <- lookup c symbolAccents -> accented mark rest
      rest ->
        let (name, after) = span isAlpha rest
         in case () of
              _
                | null name -> go after
                | Just mark <- lookup name letterAccents -> accented mark (dropWhile isSpace after)
                | Just letter <- lookup name letters -> letter <> go (dropEmptyGroup after)
                | otherwise -> go after

    -- An accent applies to the next character, which may be braced or itself a
    -- command. LaTeX puts accents on the dotless \i and \j so the accent replaces
    -- the dot; in Unicode that is the plain letter plus the accent.
    accented mark = \case
      '{' : '\\' : rest | (name, '}' : after) <- span isAlpha rest, Just base <- accentBase name -> base <> [mark] <> go after
      '{' : c : '}' : rest -> c : mark : go rest
      '\\' : rest | (name, after) <- span isAlpha rest, Just base <- accentBase name -> base <> [mark] <> go after
      c : rest -> c : mark : go rest
      [] -> []

    accentBase = \case
      "i" -> Just "i"
      "j" -> Just "j"
      name -> lookup name letters

    dropEmptyGroup = \case
      '{' : '}' : rest -> rest
      ' ' : rest -> rest
      rest -> rest

    symbolAccents =
      [ ('\'', '\x0301'),
        ('`', '\x0300'),
        ('^', '\x0302'),
        ('"', '\x0308'),
        ('~', '\x0303'),
        ('=', '\x0304'),
        ('.', '\x0307')
      ]
    letterAccents =
      [ ("v", '\x030C'),
        ("c", '\x0327'),
        ("u", '\x0306'),
        ("H", '\x030B'),
        ("k", '\x0328'),
        ("r", '\x030A'),
        ("d", '\x0323')
      ]
    letters =
      [ ("ss", "ß"),
        ("o", "ø"),
        ("O", "Ø"),
        ("l", "ł"),
        ("L", "Ł"),
        ("aa", "å"),
        ("AA", "Å"),
        ("ae", "æ"),
        ("AE", "Æ"),
        ("oe", "œ"),
        ("OE", "Œ"),
        ("i", "ı"),
        ("j", "ȷ")
      ]
