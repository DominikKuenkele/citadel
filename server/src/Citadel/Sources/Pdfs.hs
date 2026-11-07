module Citadel.Sources.Pdfs (fetchPdf) where

import Citadel.Domain.Pdf (looksLikePdf, maxPdfBytes)
import Citadel.Sources.Http (Endpoint (..))
import Citadel.Telemetry (traced)
import Control.Exception (try)
import Data.ByteString.Lazy qualified as LBS
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (decodeUtf8Lenient)
import Network.HTTP.Client (HttpException, httpLbs, parseRequest, requestHeaders, responseBody, responseHeaders, responseStatus)
import Network.HTTP.Types (statusCode)

-- The PDF at a path of the source, and the file name the source gives it (arXiv's names
-- carry the version, e.g. 2601.08892v2.pdf). Someone is waiting for it, so a failure isn't
-- retried but answered, and the next source can be tried.
fetchPdf :: Endpoint -> Text -> IO (Either Text (LBS.ByteString, Maybe Text))
fetchPdf endpoint path = traced "pdf.fetch" $ do
  request <- parseRequest (Text.unpack (endpoint.baseUrl <> path))
  result <- try @HttpException (httpLbs request {requestHeaders = ("User-Agent", "citadel") : requestHeaders request} endpoint.manager)
  pure $ case result of
    Left _ -> Left "The source couldn't be reached."
    Right response
      | code <- statusCode (responseStatus response), code >= 300 -> Left ("The source answered " <> Text.pack (show code) <> ".")
      | otherwise -> checked (responseHeaders response) (responseBody response)
  where
    checked headers body
      | LBS.length body > fromIntegral maxPdfBytes = Left "The PDF is larger than 50 MB."
      | not (looksLikePdf body) = Left "The source didn't send a PDF."
      | otherwise = Right (body, lookup "Content-Disposition" headers >>= fileName . decodeUtf8Lenient)
    fileName disposition = case Text.breakOn "filename=" disposition of
      (_, rest) | not (Text.null rest) -> Just (Text.takeWhile (\c -> c /= '"' && c /= ';') (Text.dropWhile (== '"') (Text.drop 9 rest)))
      _ -> Nothing
