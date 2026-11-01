module Citadel.Web.PaperCard (paperCard) where

import Citadel.Domain.ArxivId (arxivIdText)
import Citadel.Domain.Paper (StoredPaper (..))
import Data.Maybe (catMaybes, fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Lucid

paperCard :: StoredPaper -> Html () -> Html ()
paperCard paper extra = article_ $ do
  h4_ $ a_ [href_ ("https://arxiv.org/abs/" <> arxivIdText paper.arxivId)] (toHtml paper.title)
  p_ $ small_ (toHtml (authorsLabel paper.authors))
  case catMaybes [paper.venue, paper.comment, citations <$> paper.citationCount] of
    [] -> pure ()
    details -> p_ $ small_ (toHtml (Text.intercalate " · " details))
  p_ (toHtml (fromMaybe (firstSentence paper.abstract) paper.tldr))
  extra
  where
    citations n = Text.pack (show n) <> " citations"

authorsLabel :: [Text] -> Text
authorsLabel authors
  | length authors > 4 = Text.intercalate ", " (take 4 authors) <> " et al."
  | otherwise = Text.intercalate ", " authors

firstSentence :: Text -> Text
firstSentence abstract = case Text.breakOn ". " abstract of
  (sentence, rest) | not (Text.null rest) -> sentence <> "."
  _ -> abstract
