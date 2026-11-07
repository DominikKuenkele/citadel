module Citadel.Domain.Latex (fromLatex) where

import Data.Char (isAlpha, isSpace)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Normalize (NormalizationMode (NFC), normalize)

-- Turns the LaTeX found in BibTeX and arXiv titles, author names and abstracts into
-- plain Unicode, so names like {\v{Z}}elezn{\'y} display and match a search for
-- "Železný". Formatting commands keep their content; braces and math delimiters are
-- dropped, and in math, scripts become Unicode ones where those exist (FAC$^2$E is FAC²E).
fromLatex :: Text -> Text
fromLatex = normalize NFC . Text.unwords . Text.words . Text.pack . go False . Text.unpack
  where
    go math = \case
      [] -> []
      '\\' : rest -> command math rest
      '$' : rest -> go (not math) rest
      '^' : rest | math -> script math '^' superscripts rest
      '_' : rest | math -> script math '_' subscripts rest
      '-' : '-' : '-' : rest -> '—' : go math rest
      '-' : '-' : rest -> '–' : go math rest
      '`' : '`' : rest -> '“' : go math rest
      '\'' : '\'' : rest -> '”' : go math rest
      '~' : rest -> ' ' : go math rest
      c : rest
        | c `elem` ("{}" :: String) -> go math rest
        | otherwise -> c : go math rest

    command math = \case
      c : rest | c `elem` ("%&_#${}" :: String) -> c : go math rest
      c : rest | Just mark <- lookup c symbolAccents -> accented math mark rest
      rest ->
        let (name, after) = span isAlpha rest
         in case () of
              _
                | null name -> go math after
                | Just mark <- lookup name letterAccents -> accented math mark (dropWhile isSpace after)
                | Just letter <- lookup name letters -> letter <> go math (dropEmptyGroup after)
                | otherwise -> go math after

    -- A script without a Unicode form for every character keeps its marker: X_{NLG}.
    script math marker table rest =
      let (inner, after) = case rest of
            '{' : more | (group, '}' : afterGroup) <- break (== '}') more -> (group, afterGroup)
            c : more -> ([c], more)
            [] -> ([], [])
       in fromMaybe (marker : inner) (traverse (`lookup` table) inner) <> go math after

    -- An accent applies to the next character, which may be braced or itself a
    -- command. LaTeX puts accents on the dotless \i and \j so the accent replaces
    -- the dot; in Unicode that is the plain letter plus the accent.
    accented math mark = \case
      '{' : '\\' : rest | (name, '}' : after) <- span isAlpha rest, Just base <- accentBase name -> base <> [mark] <> go math after
      '{' : c : '}' : rest -> c : mark : go math rest
      '\\' : rest | (name, after) <- span isAlpha rest, Just base <- accentBase name -> base <> [mark] <> go math after
      c : rest -> c : mark : go math rest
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
    superscripts = zip "0123456789+-=()abcdefghijklmnoprstuvwxyzABDEGHIJKLMNOPRTUVW" "⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻⁼⁽⁾ᵃᵇᶜᵈᵉᶠᵍʰⁱʲᵏˡᵐⁿᵒᵖʳˢᵗᵘᵛʷˣʸᶻᴬᴮᴰᴱᴳᴴᴵᴶᴷᴸᴹᴺᴼᴾᴿᵀᵁⱽᵂ"
    subscripts = zip "0123456789+-=()aehijklmnoprstuvx" "₀₁₂₃₄₅₆₇₈₉₊₋₌₍₎ₐₑₕᵢⱼₖₗₘₙₒₚᵣₛₜᵤᵥₓ"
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
