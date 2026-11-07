module Citadel.Domain.Pdf
  ( PdfSource (..),
    sourceText,
    importFrom,
    looksLikePdf,
    maxPdfBytes,
    pdfFileName,
  )
where

import Citadel.Domain.AclId (AclId, aclIdText)
import Citadel.Domain.ArxivId (ArxivId, arxivIdText)
import Data.ByteString.Lazy qualified as LBS
import Data.Text (Text)
import Data.Text qualified as Text

data PdfSource = AnthologyPdf | ArxivPdf | Upload
  deriving stock (Eq, Show)

sourceText :: PdfSource -> Text
sourceText = \case
  AnthologyPdf -> "anthology"
  ArxivPdf -> "arxiv"
  Upload -> "upload"

-- Where a paper's PDF can be imported from, the published version first, each with its
-- path at that source.
importFrom :: Maybe AclId -> Maybe ArxivId -> [(PdfSource, Text)]
importFrom aclId arxivId =
  [(AnthologyPdf, "/" <> aclIdText a <> ".pdf") | Just a <- [aclId]]
    <> [(ArxivPdf, "/pdf/" <> arxivIdText a) | Just a <- [arxivId]]

-- Every PDF starts so; anything else, like an error page served instead, is refused.
looksLikePdf :: LBS.ByteString -> Bool
looksLikePdf = LBS.isPrefixOf "%PDF-"

maxPdfBytes :: Int
maxPdfBytes = 50 * 1024 * 1024

-- "<key> - <title>.pdf", like JabRef names them: characters file systems don't allow
-- become "_", and long titles are cut so the name stays within 150 characters.
pdfFileName :: Text -> Text -> Text
pdfFileName key title = key <> " - " <> shortened <> ".pdf"
  where
    cleaned = Text.unwords (Text.words (Text.map (\c -> if c `elem` ("/\\:*?\"<>|" :: String) || c < ' ' then '_' else c) title))
    room = 150 - Text.length key - Text.length " - .pdf"
    shortened
      | Text.length cleaned <= room = cleaned
      | otherwise = Text.stripEnd (Text.take (max 1 (room - 1)) cleaned) <> "…"
