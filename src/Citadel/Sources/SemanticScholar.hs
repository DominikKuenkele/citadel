module Citadel.Sources.SemanticScholar
  ( Client,
    newClient,
    batchLimit,
    fetchEnrichments,
    fetchCitations,
    parseEnrichments,
    parseCitations,
  )
where

import Citadel.Domain.ArxivId (ArxivId, arxivIdText)
import Citadel.Domain.Paper (Citations (..), Enrichment (..))
import Citadel.Sources.Http (send)
import Citadel.Telemetry (traced)
import Control.Concurrent (MVar, modifyMVar, newMVar, threadDelay)
import Control.Exception (throwIO)
import Control.Monad (join, when)
import Data.Aeson (Value, object, withObject, (.!=), (.:), (.:?), (.=))
import Data.Aeson qualified as Aeson
import Data.Aeson.Types (Parser, parseEither)
import Data.Bifunctor (first)
import Data.ByteString.Lazy qualified as LBS
import Data.Int (Int32)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (encodeUtf8)
import GHC.Clock (getMonotonicTime)
import Network.HTTP.Client (Manager, RequestBody (..), method, parseRequest, requestBody, requestHeaders)

data Client = Client
  { manager :: Manager,
    apiKey :: Text,
    lastRequestAt :: MVar Double
  }

newClient :: Manager -> Text -> IO Client
newClient manager apiKey = Client manager apiKey <$> newMVar 0

batchLimit :: Int
batchLimit = 500

fetchEnrichments :: Client -> [ArxivId] -> IO [Maybe Enrichment]
fetchEnrichments client = traced "semantic_scholar.enrich" . batch client "corpusId,tldr,venue,citationCount,embedding.specter_v2,authors.hIndex" parseEnrichments

fetchCitations :: Client -> [ArxivId] -> IO [Maybe Citations]
fetchCitations client = traced "semantic_scholar.citations" . batch client "citationCount,venue,authors.hIndex" parseCitations

-- Results come back in request order, with null for papers S2 doesn't know (yet).
batch :: Client -> Text -> (LBS.ByteString -> Either Text [Maybe a]) -> [ArxivId] -> IO [Maybe a]
batch _ _ _ [] = pure []
batch client fields parse ids = do
  request <- parseRequest (Text.unpack ("https://api.semanticscholar.org/graph/v1/paper/batch?fields=" <> fields))
  let payload = object ["ids" .= map (("ARXIV:" <>) . arxivIdText) ids]
  body <-
    throttled client $
      send
        client.manager
        request
          { method = "POST",
            requestHeaders = [("x-api-key", encodeUtf8 client.apiKey), ("Content-Type", "application/json")],
            requestBody = RequestBodyLBS (Aeson.encode payload)
          }
  either (throwIO . userError . Text.unpack) pure (parse body)

-- The API key allows one request per second across all endpoints. Holding the
-- lock for the whole request also keeps concurrent callers from overlapping.
throttled :: Client -> IO a -> IO a
throttled client action = modifyMVar client.lastRequestAt $ \lastAt -> do
  now <- getMonotonicTime
  when (now - lastAt < 1.1) $ threadDelay (round ((1.1 - (now - lastAt)) * 1000000))
  result <- action
  finishedAt <- getMonotonicTime
  pure (finishedAt, result)

parseEnrichments :: LBS.ByteString -> Either Text [Maybe Enrichment]
parseEnrichments = decodeBatch enrichment

parseCitations :: LBS.ByteString -> Either Text [Maybe Citations]
parseCitations = decodeBatch $ withObject "paper" $ \paper -> do
  citationCount <- paper .:? "citationCount" .!= 0
  venue <- paper .:? "venue"
  authorHIndexes <- hIndexes paper
  pure Citations {citationCount, venue = venue >>= publishedVenue, authorHIndexes}

decodeBatch :: (Value -> Parser a) -> LBS.ByteString -> Either Text [Maybe a]
decodeBatch decode body = first Text.pack (Aeson.eitherDecode body >>= parseEither (traverse (traverse decode)))

enrichment :: Value -> Parser Enrichment
enrichment = withObject "paper" $ \paper -> do
  corpusId <- paper .: "corpusId"
  tldr <- paper .:? "tldr" >>= fmap join . traverse (.:? "text")
  venue <- paper .:? "venue"
  citationCount <- paper .:? "citationCount" .!= 0
  embedding <- paper .:? "embedding" >>= traverse (.: "vector")
  authorHIndexes <- hIndexes paper
  pure Enrichment {corpusId, tldr, venue = venue >>= publishedVenue, citationCount, embedding, authorHIndexes}

hIndexes :: Aeson.Object -> Parser [Maybe Int32]
hIndexes paper = paper .:? "authors" .!= [] >>= traverse (withObject "author" (.:? "hIndex"))

-- S2 reports plain preprints with arXiv itself as their venue.
publishedVenue :: Text -> Maybe Text
publishedVenue v
  | Text.null v || v == "arXiv.org" = Nothing
  | otherwise = Just v
