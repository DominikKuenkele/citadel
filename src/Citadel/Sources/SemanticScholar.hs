module Citadel.Sources.SemanticScholar (batchLimit, fetchEnrichments, parseBatch) where

import Citadel.Domain.ArxivId (ArxivId, arxivIdText)
import Citadel.Domain.Paper (Enrichment (..))
import Citadel.Sources.Http (send)
import Citadel.Telemetry (traced)
import Control.Exception (throwIO)
import Control.Monad (join)
import Data.Aeson (Value, object, withObject, (.!=), (.:), (.:?), (.=))
import Data.Aeson qualified as Aeson
import Data.Aeson.Types (Parser, parseEither)
import Data.Bifunctor (first)
import Data.ByteString.Lazy qualified as LBS
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (encodeUtf8)
import Network.HTTP.Client (Manager, RequestBody (..), method, parseRequest, requestBody, requestHeaders)

batchLimit :: Int
batchLimit = 500

-- Results come back in request order, with null for papers S2 doesn't know (yet).
fetchEnrichments :: Manager -> Text -> [ArxivId] -> IO [Maybe Enrichment]
fetchEnrichments _ _ [] = pure []
fetchEnrichments manager apiKey ids = traced "semantic_scholar.paper_batch" $ do
  request <- parseRequest "https://api.semanticscholar.org/graph/v1/paper/batch?fields=corpusId,tldr,venue,citationCount,embedding.specter_v2"
  let payload = object ["ids" .= map (("ARXIV:" <>) . arxivIdText) ids]
  body <-
    send
      manager
      request
        { method = "POST",
          requestHeaders = [("x-api-key", encodeUtf8 apiKey), ("Content-Type", "application/json")],
          requestBody = RequestBodyLBS (Aeson.encode payload)
        }
  either (throwIO . userError . Text.unpack) pure (parseBatch body)

parseBatch :: LBS.ByteString -> Either Text [Maybe Enrichment]
parseBatch body = first Text.pack (Aeson.eitherDecode body >>= parseEither (traverse (traverse enrichment)))

enrichment :: Value -> Parser Enrichment
enrichment = withObject "paper" $ \paper -> do
  corpusId <- paper .: "corpusId"
  tldr <- paper .:? "tldr" >>= fmap join . traverse (.:? "text")
  venue <- paper .:? "venue"
  citationCount <- paper .:? "citationCount" .!= 0
  embedding <- paper .:? "embedding" >>= traverse (.: "vector")
  pure Enrichment {corpusId, tldr, venue = venue >>= publishedVenue, citationCount, embedding}

-- S2 reports plain preprints with arXiv itself as their venue.
publishedVenue :: Text -> Maybe Text
publishedVenue v
  | Text.null v || v == "arXiv.org" = Nothing
  | otherwise = Just v
