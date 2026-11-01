module Citadel.Sources.SemanticScholar
  ( Client,
    newClient,
    batchLimit,
    fetchEnrichments,
    fetchCitations,
    VenuePage (..),
    searchVenue,
    alternateVenueNames,
    parseVenuePage,
    parseEnrichments,
    parseCitations,
  )
where

import Citadel.Domain.AclId (parseAclId)
import Citadel.Domain.ArxivId (parseArxivId)
import Citadel.Domain.Paper (Citations (..), DatePrecision (..), Enrichment (..), VenuePaper (..))
import Citadel.Sources.Http (send)
import Citadel.Telemetry (traced)
import Control.Applicative ((<|>))
import Control.Concurrent (MVar, modifyMVar, newMVar, threadDelay)
import Control.Exception (throwIO)
import Control.Monad (join, mfilter, when)
import Data.Aeson (Value, object, withObject, (.!=), (.:), (.:?), (.=))
import Data.Aeson qualified as Aeson
import Data.Aeson.Types (Parser, parseEither)
import Data.Bifunctor (first)
import Data.ByteString.Lazy qualified as LBS
import Data.Int (Int32)
import Data.Maybe (catMaybes, fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (encodeUtf8)
import Data.Time (fromGregorian)
import Data.Time.Format.ISO8601 (iso8601ParseM)
import GHC.Clock (getMonotonicTime)
import Network.HTTP.Client (Manager, RequestBody (..), method, parseRequest, requestBody, requestHeaders, setQueryString)

data Client = Client
  { manager :: Manager,
    apiKey :: Text,
    lastRequestAt :: MVar Double
  }

newClient :: Manager -> Text -> IO Client
newClient manager apiKey = Client manager apiKey <$> newMVar 0

batchLimit :: Int
batchLimit = 500

fetchEnrichments :: Client -> [Text] -> IO [Maybe Enrichment]
fetchEnrichments client = traced "semantic_scholar.enrich" . batch client "corpusId,tldr,venue,citationCount,embedding.specter_v2,authors.hIndex" parseEnrichments

fetchCitations :: Client -> [Text] -> IO [Maybe Citations]
fetchCitations client = traced "semantic_scholar.citations" . batch client "citationCount,venue,authors.hIndex" parseCitations

data VenuePage = VenuePage
  { total :: Int,
    papers :: [Maybe VenuePaper],
    token :: Maybe Text
  }

-- One page (up to 1000 papers) of a venue's papers, optionally only from a year on;
-- pass the previous page's token to continue.
searchVenue :: Client -> Text -> Maybe Integer -> Maybe Text -> IO VenuePage
searchVenue client query sinceYear token = traced "semantic_scholar.venue_search" $ do
  let params =
        [("venue", Just query), ("fields", Just "externalIds,title,abstract,authors,year,publicationDate,venue")]
          <> [("year", Just (Text.pack (show y) <> "-")) | Just y <- [sinceYear]]
          <> [("token", Just t) | Just t <- [token]]
  request <- parseRequest "https://api.semanticscholar.org/graph/v1/paper/search/bulk"
  body <-
    throttled client $
      send client.manager (setQueryString [(encodeUtf8 k, encodeUtf8 <$> v) | (k, v) <- params] request) {requestHeaders = [("x-api-key", encodeUtf8 client.apiKey)]}
  either (throwIO . userError . Text.unpack) pure (parseVenuePage body)

-- The venue's other names, looked up through one of its papers.
alternateVenueNames :: Client -> Text -> IO [Text]
alternateVenueNames client ref =
  traced "semantic_scholar.venue_names" $
    concat . catMaybes <$> batch client "publicationVenue" (decodeBatch alternates) [ref]
  where
    alternates = withObject "paper" $ \paper -> do
      venue <- paper .:? "publicationVenue"
      maybe (pure []) (withObject "venue" (\v -> v .:? "alternate_names" .!= [])) venue

parseVenuePage :: LBS.ByteString -> Either Text VenuePage
parseVenuePage body = first Text.pack $ do
  value <- Aeson.eitherDecode body
  flip parseEither value $ withObject "page" $ \page -> do
    total <- page .: "total"
    token <- page .:? "token"
    papers <- page .:? "data" .!= [] >>= traverse (\p -> (Just <$> venuePaper p) <|> pure Nothing)
    pure VenuePage {total, papers, token}

-- Papers without a year can't be placed in time, so they are skipped like unreadable ones.
venuePaper :: Value -> Parser VenuePaper
venuePaper = withObject "paper" $ \paper -> do
  ids <- paper .: "externalIds"
  corpusId <- ids .: "CorpusId"
  arxivId <- (>>= parseArxivId) <$> ids .:? "ArXiv"
  aclId <- (>>= parseAclId) <$> ids .:? "ACL"
  title <- paper .: "title"
  abstract <- paper .:? "abstract"
  authors <- paper .:? "authors" .!= [] >>= traverse (withObject "author" (.: "name"))
  venue <- paper .: "venue"
  year <- paper .: "year"
  date <- paper .:? "publicationDate"
  let day = date >>= iso8601ParseM . Text.unpack
  pure
    VenuePaper
      { corpusId,
        arxivId,
        aclId,
        title,
        abstract = mfilter (not . Text.null) abstract,
        authors,
        venue,
        publishedOn = fromMaybe (fromGregorian year 1 1) day,
        precision = maybe YearPrecision (const DayPrecision) day
      }

-- Papers are referenced as S2 understands them (ARXIV:…, ACL:…, CorpusId:…). Results
-- come back in request order, with null for papers S2 doesn't know (yet).
batch :: Client -> Text -> (LBS.ByteString -> Either Text [Maybe a]) -> [Text] -> IO [Maybe a]
batch _ _ _ [] = pure []
batch client fields parse refs = do
  request <- parseRequest (Text.unpack ("https://api.semanticscholar.org/graph/v1/paper/batch?fields=" <> fields))
  let payload = object ["ids" .= refs]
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
