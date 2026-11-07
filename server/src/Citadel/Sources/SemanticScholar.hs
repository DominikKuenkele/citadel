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

import Citadel.Domain.AclId (aclIdText, parseAclId)
import Citadel.Domain.ArxivId (arxivIdText, parseArxivId)
import Citadel.Domain.Paper (Citations (..), DatePrecision (..), Enrichment (..), VenuePaper (..))
import Citadel.Sources.Http (HttpStatusError (..), send)
import Citadel.Telemetry (traced)
import Control.Applicative ((<|>))
import Control.Concurrent (MVar, modifyMVar, newMVar, threadDelay)
import Control.Exception (throwIO, try)
import Control.Monad (mfilter, when)
import Data.Aeson (Value, object, withObject, (.!=), (.:), (.:?), (.=))
import Data.Aeson qualified as Aeson
import Data.Aeson.Types (Parser, parseEither)
import Data.Bifunctor (first)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as LBS
import Data.Int (Int32, Int64)
import Data.Map.Strict qualified as Map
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
    baseUrl :: Text,
    apiKey :: Text,
    lastRequestAt :: MVar Double
  }

newClient :: Manager -> Text -> Text -> IO Client
newClient manager baseUrl apiKey = Client manager baseUrl apiKey <$> newMVar 0

batchLimit :: Int
batchLimit = 500

fetchEnrichments :: Client -> [Text] -> IO [Maybe Enrichment]
fetchEnrichments client = traced "semantic_scholar.enrich" . batch client "corpusId,venue,citationCount,authors.hIndex" enrichment

fetchCitations :: Client -> [Text] -> IO [Maybe Citations]
fetchCitations client = traced "semantic_scholar.citations" . batch client "citationCount,venue,authors.hIndex" citations

data VenuePage = VenuePage
  { total :: Int,
    papers :: [Maybe VenuePaper],
    token :: Maybe Text
  }

-- One page (up to 1000 papers) of a venue's papers, newest first and optionally only
-- from a year on; pass the previous page's token to continue. Newest first lets a
-- limited import keep the most recent papers.
searchVenue :: Client -> Text -> Maybe Integer -> Maybe Text -> IO VenuePage
searchVenue client query sinceYear token = traced "semantic_scholar.venue_search" $ do
  let params =
        [("venue", Just query), ("fields", Just "externalIds,title,abstract,authors,year,publicationDate,venue"), ("sort", Just "publicationDate:desc")]
          <> [("year", Just (Text.pack (show y) <> "-")) | Just y <- [sinceYear]]
          <> [("token", Just t) | Just t <- [token]]
  request <- parseRequest (Text.unpack (client.baseUrl <> "/graph/v1/paper/search/bulk"))
  body <-
    throttled client $
      send client.manager (setQueryString [(encodeUtf8 k, encodeUtf8 <$> v) | (k, v) <- params] request) {requestHeaders = [("x-api-key", encodeUtf8 client.apiKey)]}
  either (throwIO . userError . Text.unpack) pure (parseVenuePage body)

-- The venue's other names, looked up through one of its papers.
alternateVenueNames :: Client -> Text -> IO [Text]
alternateVenueNames client ref =
  traced "semantic_scholar.venue_names" $
    concat . catMaybes <$> batch client "publicationVenue" alternates [ref]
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
  doi <- fmap Text.toLower <$> ids .:? "DOI"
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
        doi,
        title,
        abstract = mfilter (not . Text.null) abstract,
        authors,
        venue,
        publishedOn = fromMaybe (fromGregorian year 1 1) day,
        precision = maybe YearPrecision (const DayPrecision) day
      }

-- Papers are referenced as S2 understands them (ARXIV:…, ACL:…, CorpusId:…).
batch :: Client -> Text -> (Value -> Parser a) -> [Text] -> IO [Maybe a]
batch _ _ _ [] = pure []
batch client fields decode refs = do
  request <- parseRequest (Text.unpack (client.baseUrl <> "/graph/v1/paper/batch?fields=externalIds," <> fields))
  let payload = object ["ids" .= refs]
  answer <-
    try . throttled client $
      send
        client.manager
        request
          { method = "POST",
            requestHeaders = [("x-api-key", encodeUtf8 client.apiKey), ("Content-Type", "application/json")],
            requestBody = RequestBodyLBS (Aeson.encode payload)
          }
  case answer of
    -- S2 answers a batch in which it knows none of the papers with this error instead of nulls.
    Left (HttpStatusError 400 body) | "No valid paper ids given" `BS.isInfixOf` LBS.toStrict body -> pure (map (const Nothing) refs)
    Left err -> throwIO err
    Right body -> either (throwIO . userError . Text.unpack) pure (decodeBatch decode refs body)

-- The API key allows one request per second across all endpoints. Holding the
-- lock for the whole request also keeps concurrent callers from overlapping.
throttled :: Client -> IO a -> IO a
throttled client action = modifyMVar client.lastRequestAt $ \lastAt -> do
  now <- getMonotonicTime
  when (now - lastAt < 1.1) $ threadDelay (round ((1.1 - (now - lastAt)) * 1000000))
  result <- action
  finishedAt <- getMonotonicTime
  pure (finishedAt, result)

parseEnrichments :: [Text] -> LBS.ByteString -> Either Text [Maybe Enrichment]
parseEnrichments = decodeBatch enrichment

parseCitations :: [Text] -> LBS.ByteString -> Either Text [Maybe Citations]
parseCitations = decodeBatch citations

citations :: Value -> Parser Citations
citations = withObject "paper" $ \paper -> do
  citationCount <- paper .:? "citationCount" .!= 0
  venue <- paper .:? "venue"
  authorHIndexes <- hIndexes paper
  pure Citations {citationCount, venue = venue >>= publishedVenue, authorHIndexes}

-- Answers come in request order with null for unknown papers, but S2 sometimes leaves a
-- paper out entirely, which shifts every later answer onto the wrong paper. So answers
-- are matched to the refs by the ids they carry instead of by position.
decodeBatch :: (Value -> Parser a) -> [Text] -> LBS.ByteString -> Either Text [Maybe a]
decodeBatch decode refs body = first Text.pack $ do
  answers <- Aeson.eitherDecode body >>= parseEither (traverse (traverse (\v -> (,) <$> answeredRefs v <*> decode v)))
  let byRef = Map.fromList [(ref, answer) | Just (answered, answer) <- answers, ref <- answered]
  pure (map (`Map.lookup` byRef) refs)

answeredRefs :: Value -> Parser [Text]
answeredRefs = withObject "paper" $ \paper -> do
  ids <- paper .: "externalIds"
  corpusId <- ids .: "CorpusId"
  arxivId <- (>>= parseArxivId) <$> ids .:? "ArXiv"
  aclId <- (>>= parseAclId) <$> ids .:? "ACL"
  doi <- ids .:? "DOI"
  pure $
    ("CorpusId:" <> Text.pack (show (corpusId :: Int64)))
      : ["ARXIV:" <> arxivIdText a | Just a <- [arxivId]]
        <> ["ACL:" <> aclIdText a | Just a <- [aclId]]
        -- DOIs are case-insensitive, and S2 writes arXiv's as 10.48550/arXiv.….
        <> ["DOI:" <> Text.toLower d | Just d <- [doi]]

enrichment :: Value -> Parser Enrichment
enrichment = withObject "paper" $ \paper -> do
  corpusId <- paper .: "corpusId"
  aclId <- paper .: "externalIds" >>= fmap (>>= parseAclId) . (.:? "ACL")
  venue <- paper .:? "venue"
  citationCount <- paper .:? "citationCount" .!= 0
  authorHIndexes <- hIndexes paper
  pure Enrichment {corpusId, aclId, venue = venue >>= publishedVenue, citationCount, authorHIndexes}

hIndexes :: Aeson.Object -> Parser [Maybe Int32]
hIndexes paper = paper .:? "authors" .!= [] >>= traverse (withObject "author" (.:? "hIndex"))

-- S2 reports plain preprints with arXiv itself as their venue.
publishedVenue :: Text -> Maybe Text
publishedVenue v
  | Text.null v || v == "arXiv.org" = Nothing
  | otherwise = Just v
