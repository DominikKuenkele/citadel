module Citadel.Domain.Pdf
  ( PdfSource (..),
    sourceText,
    importFrom,
    looksLikePdf,
    looksLikeAnnotations,
    isSha256,
    maxPdfBytes,
    pdfFileName,
    documentName,
  )
where

import Citadel.Domain.AclId (AclId, aclIdText)
import Citadel.Domain.ArxivId (ArxivId, arxivIdText)
import Data.ByteString.Lazy qualified as LBS
import Data.Char (isDigit)
import Data.Text (Text)
import Data.Text qualified as Text

data PdfSource = AnthologyPdf | ArxivPdf | Upload
  deriving stock (Eq, Show)

sourceText :: PdfSource -> Text
sourceText = \case
  AnthologyPdf -> "anthology"
  ArxivPdf -> "arxiv"
  Upload -> "upload"

importFrom :: Maybe AclId -> Maybe ArxivId -> [(PdfSource, Text)]
importFrom aclId arxivId =
  [(AnthologyPdf, "/" <> aclIdText a <> ".pdf") | Just a <- [aclId]]
    <> [(ArxivPdf, "/pdf/" <> arxivIdText a) | Just a <- [arxivId]]

looksLikePdf :: LBS.ByteString -> Bool
looksLikePdf = LBS.isPrefixOf "%PDF-"

looksLikeAnnotations :: LBS.ByteString -> Bool
looksLikeAnnotations = LBS.isPrefixOf "PK\3\4"

isSha256 :: Text -> Bool
isSha256 hash = Text.length hash == 64 && Text.all (\c -> isDigit c || c `elem` ['a' .. 'f']) hash

maxPdfBytes :: Int
maxPdfBytes = 50 * 1024 * 1024

-- A reMarkable shows its documents' names as they are; only file systems need the title cleaned.
documentName :: Text -> Text -> Text
documentName key title = key <> " - " <> Text.unwords (Text.words title) <> ".pdf"

pdfFileName :: Text -> Text -> Text
pdfFileName key title = key <> " - " <> shortened <> ".pdf"
  where
    cleaned = Text.unwords (Text.words (Text.map (\c -> if c `elem` ("/\\:*?\"<>|" :: String) || c < ' ' then '_' else c) title))
    room = 150 - Text.length key - Text.length " - .pdf"
    shortened
      | Text.length cleaned <= room = cleaned
      | otherwise = Text.stripEnd (Text.take (max 1 (room - 1)) cleaned) <> "…"
