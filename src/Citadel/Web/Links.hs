module Citadel.Web.Links (paperUrl, pdfUrl) where

import Citadel.Domain.AclId (aclIdText)
import Citadel.Domain.ArxivId (arxivIdText)
import Citadel.Domain.Paper (PaperIds (..))
import Data.Text (Text)
import Data.Text qualified as Text

-- arXiv and the Anthology have the paper itself; Semantic Scholar is the fallback.
paperUrl :: PaperIds -> Maybe Text
paperUrl ids
  | Just a <- ids.arxivId = Just ("https://arxiv.org/abs/" <> arxivIdText a)
  | Just a <- ids.aclId = Just ("https://aclanthology.org/" <> aclIdText a)
  | Just c <- ids.corpusId = Just ("https://api.semanticscholar.org/CorpusId:" <> Text.pack (show c))
  | otherwise = Nothing

pdfUrl :: PaperIds -> Maybe Text
pdfUrl ids
  | Just a <- ids.arxivId = Just ("https://arxiv.org/pdf/" <> arxivIdText a)
  | Just a <- ids.aclId = Just ("https://aclanthology.org/" <> aclIdText a <> ".pdf")
  | otherwise = Nothing
