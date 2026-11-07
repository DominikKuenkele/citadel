module Citadel.Web.Links (paperUrl, pdfUrl) where

import Citadel.Domain.AclId (aclIdText)
import Citadel.Domain.ArxivId (arxivIdText)
import Citadel.Domain.Paper (PaperIds (..))
import Data.Text (Text)
import Data.Text qualified as Text

-- The Anthology has the published version, arXiv a preprint; Semantic Scholar is the fallback.
paperUrl :: PaperIds -> Maybe Text
paperUrl ids
  | Just a <- ids.aclId = Just ("https://aclanthology.org/" <> aclIdText a)
  | Just a <- ids.arxivId = Just ("https://arxiv.org/abs/" <> arxivIdText a)
  | Just c <- ids.corpusId = Just ("https://api.semanticscholar.org/CorpusId:" <> Text.pack (show c))
  | otherwise = Nothing

pdfUrl :: PaperIds -> Maybe Text
pdfUrl ids
  | Just a <- ids.aclId = Just ("https://aclanthology.org/" <> aclIdText a <> ".pdf")
  | Just a <- ids.arxivId = Just ("https://arxiv.org/pdf/" <> arxivIdText a)
  | otherwise = Nothing
