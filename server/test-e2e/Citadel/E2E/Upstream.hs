module Citadel.E2E.Upstream
  ( Upstream (..),
    S2Paper (..),
    OAWork (..),
    newUpstream,
    upstreamApp,
    embeddingAlong,
  )
where

import Codec.Compression.GZip qualified as GZip
import Control.Monad (join)
import Data.Aeson (Value (..), object, (.=))
import Data.Aeson qualified as Aeson
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString qualified as BS
import Data.ByteString.Base64 qualified as Base64
import Data.ByteString.Lazy qualified as LBS
import Data.IORef (IORef, atomicModifyIORef', newIORef, readIORef)
import Data.Maybe (fromMaybe, mapMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (decodeUtf8, encodeUtf8)
import Network.HTTP.Types (hContentType, status200, status304, status400, status403, status404, status422, status429, status503)
import Network.Wai (Application, pathInfo, queryString, requestHeaders, responseLBS, strictRequestBody)

data S2Paper = S2Paper
  { corpusId :: Int,
    arxivId :: Maybe Text,
    aclId :: Maybe Text,
    doi :: Maybe Text,
    citationCount :: Int,
    venue :: Text,
    hIndexes :: [Int]
  }

data OAWork = OAWork
  { oaId :: Text,
    oaDoi :: Text,
    oaArxiv :: Maybe Text,
    oaAcl :: Maybe Text,
    oaCitations :: Int,
    oaVenue :: Maybe Text,
    oaAuthors :: [(Text, Int)]
  }

data Upstream = Upstream
  { s2Papers :: IORef [S2Paper],
    oaWorks :: IORef [OAWork],
    s2LeftOut :: IORef [Text],
    s2Down :: IORef Bool,
    s2Refusals :: IORef Int,
    anthologyDownloads :: IORef Int
  }

newUpstream :: IO Upstream
newUpstream = Upstream <$> newIORef [] <*> newIORef [] <*> newIORef [] <*> newIORef False <*> newIORef 0 <*> newIORef 0

-- A unit vector along one of the 768 dimensions, so tests control cosine similarities.
embeddingAlong :: [(Int, Float)] -> [Float]
embeddingAlong weights = [sum [w | (i, w) <- weights, i == d] / norm | d <- [0 .. 767]]
  where
    norm = sqrt (sum [w * w | (_, w) <- weights])

upstreamApp :: Upstream -> Application
upstreamApp upstream request respond = case pathInfo request of
  ["oai"]
    | Just _ <- param "resumptionToken" -> xml "test/fixtures/oai-empty.xml"
    | param "verb" == Just "GetRecord", param "identifier" /= Just "oai:arXiv.org:cmp-lg/9710001" -> xml "test/fixtures/oai-empty.xml"
    | otherwise -> xml "test/fixtures/oai-page.xml"
  ["anthology+abstracts.bib.gz"]
    | lookup "If-None-Match" (requestHeaders request) == Just etag -> respond (responseLBS status304 [] "")
    | otherwise -> do
        atomicModifyIORef' upstream.anthologyDownloads (\n -> (n + 1, ()))
        bib <- LBS.readFile "test/fixtures/anthology.bib"
        respond (responseLBS status200 [("ETag", etag)] (GZip.compress bib))
  ["graph", "v1", "paper", "batch"] -> s2 $ do
    body <- strictRequestBody request
    papers <- readIORef upstream.s2Papers
    leftOut <- readIORef upstream.s2LeftOut
    let refs = maybe [] (mapMaybe asText) (Aeson.decode body >>= lookupKey "ids")
        answer ref = case [p | p <- papers, ref `elem` refsOf p] of
          p : _ -> Just (paperJson p)
          [] -> Just Null
    let answers = [a | ref <- refs, ref `notElem` leftOut, Just a <- [answer ref]]
    -- Like S2, a batch it knows none of the papers of is an error rather than all nulls.
    pure $
      if all (== Null) answers
        then Left "{\"error\":\"No valid paper ids given\"}\n"
        else Right (Aeson.encode answers)
  ["works"] -> do
    works <- readIORef upstream.oaWorks
    let asked = maybe [] (Text.splitOn "|") (param "filter" >>= Text.stripPrefix "doi:")
        matches w = w.oaDoi `elem` asked || any (\a -> ("10.48550/arxiv." <> Text.toLower a) `elem` asked) w.oaArxiv
    json (object ["results" .= [workJson w | w <- works, matches w]])
  ["authors"] -> do
    works <- readIORef upstream.oaWorks
    let asked = maybe [] (Text.splitOn "|") (param "filter" >>= Text.stripPrefix "ids.openalex:")
    json (object ["results" .= [object ["id" .= ("https://openalex.org/" <> a), "summary_stats" .= object ["h_index" .= h]] | w <- works, (a, h) <- w.oaAuthors, a `elem` asked]])
  ["pdf", arxivId] -> respond (responseLBS status200 [(hContentType, "application/pdf"), ("Content-Disposition", "inline; filename=\"" <> encodeUtf8 arxivId <> "v2.pdf\"")] ("%PDF-1.7 arXiv " <> LBS.fromStrict (encodeUtf8 arxivId)))
  [file]
    | Just aclId <- Text.stripSuffix ".pdf" file, "unavailable" `Text.isInfixOf` aclId -> respond (responseLBS status503 [] "")
    | Just aclId <- Text.stripSuffix ".pdf" file -> respond (responseLBS status200 [(hContentType, "application/pdf")] ("%PDF-1.7 Anthology " <> LBS.fromStrict (encodeUtf8 aclId)))
  ["render"] -> do
    body <- strictRequestBody request
    let pdf = either (const "") id . Base64.decode . encodeUtf8 <$> (Aeson.decode body >>= lookupKey' "pdf" >>= asText)
    respond $
      if maybe False ("unreadable" `BS.isInfixOf`) pdf
        then responseLBS status422 [(hContentType, "application/json")] "{\"error\":\"written by a newer firmware\"}"
        else responseLBS status200 [(hContentType, "application/pdf")] "%PDF-1.7 annotated"
  ["health"] -> respond (responseLBS status200 [(hContentType, "application/json")] (Aeson.encode (object ["model" .= ("fake-embedder" :: Text)])))
  -- One direction per title, so equal papers get equal vectors.
  ["embed"] -> do
    body <- strictRequestBody request
    let titles = maybe [] (mapMaybe (\p -> lookupKey' "title" p >>= asText)) (Aeson.decode body >>= lookupKey "papers")
    respond . responseLBS status200 [(hContentType, "application/json")] $
      Aeson.encode (object ["model" .= ("fake-embedder" :: Text), "vectors" .= [embeddingAlong [(sum (map fromEnum (Text.unpack t)) `mod` 768, 1)] | t <- titles]])
  ["query"] -> do
    body <- strictRequestBody request
    let query = fromMaybe "" (Aeson.decode body >>= lookupKey' "query" >>= asText)
    respond . responseLBS status200 [(hContentType, "application/json")] $
      Aeson.encode (object ["model" .= ("fake-embedder" :: Text), "vector" .= embeddingAlong [(sum (map fromEnum (Text.unpack query)) `mod` 768, 1)]])
  ["graph", "v1", "paper", "search", "bulk"]
    | param "venue" /= Just "Interspeech" -> s2 (pure (Right (Aeson.encode (object ["total" .= (0 :: Int), "data" .= ([] :: [Value])]))))
    | Just _ <- param "token" -> s2 (pure (Right (Aeson.encode (object ["total" .= (3 :: Int), "data" .= ([] :: [Value])]))))
    | otherwise -> s2 (Right <$> LBS.readFile "test/fixtures/s2-bulk.json")
  _ -> respond (responseLBS status404 [] "")
  where
    etag = "\"v1\""
    param key = decodeUtf8 <$> join (lookup key (queryString request))
    json = respond . responseLBS status200 [(hContentType, "application/json")] . Aeson.encode
    xml path = LBS.readFile path >>= respond . responseLBS status200 [(hContentType, "application/xml")]
    s2 answer = do
      down <- readIORef upstream.s2Down
      refusing <- atomicModifyIORef' upstream.s2Refusals (\n -> (max 0 (n - 1), n > 0))
      if down
        then respond (responseLBS status403 [] "{\"message\":\"Forbidden\"}")
        else
          if refusing
            then respond (responseLBS status429 [] "{\"message\":\"Too Many Requests\"}")
            else answer >>= respond . either (responseLBS status400 []) (responseLBS status200 [(hContentType, "application/json")])
    lookupKey k = \case
      Object o ->
        KeyMap.lookup (Key.fromText k) o >>= \case
          Array a -> Just (foldr (:) [] a)
          _ -> Nothing
      _ -> Nothing
    lookupKey' k = \case
      Object o -> KeyMap.lookup (Key.fromText k) o
      _ -> Nothing
    asText = \case
      String t -> Just t
      _ -> Nothing

workJson :: OAWork -> Value
workJson w =
  object
    [ "id" .= ("https://openalex.org/" <> w.oaId),
      "doi" .= ("https://doi.org/" <> w.oaDoi),
      "cited_by_count" .= w.oaCitations,
      "primary_location" .= object ["source" .= fmap (\v -> object ["display_name" .= v, "type" .= ("conference" :: Text)]) w.oaVenue],
      "locations"
        .= ( [object ["landing_page_url" .= ("https://doi.org/" <> w.oaDoi)]]
               <> [object ["landing_page_url" .= ("http://arxiv.org/abs/" <> a), "source" .= object ["type" .= ("repository" :: Text)]] | Just a <- [w.oaArxiv]]
               <> [object ["pdf_url" .= ("https://aclanthology.org/" <> a <> ".pdf")] | Just a <- [w.oaAcl]]
           ),
      "authorships" .= [object ["author" .= object ["id" .= ("https://openalex.org/" <> a)]] | (a, _) <- w.oaAuthors]
    ]

refsOf :: S2Paper -> [Text]
refsOf p =
  ("CorpusId:" <> Text.pack (show p.corpusId))
    : ["ARXIV:" <> a | Just a <- [p.arxivId]]
      <> ["ACL:" <> a | Just a <- [p.aclId]]
      <> ["DOI:" <> Text.toLower d | Just d <- [p.doi]]

paperJson :: S2Paper -> Value
paperJson p =
  object
    [ "paperId" .= ("s2-" <> show p.corpusId),
      "corpusId" .= p.corpusId,
      "externalIds" .= object (("CorpusId" .= p.corpusId) : ["ArXiv" .= a | Just a <- [p.arxivId]] <> ["ACL" .= a | Just a <- [p.aclId]] <> ["DOI" .= d | Just d <- [p.doi]]),
      "venue" .= p.venue,
      "citationCount" .= p.citationCount,
      "authors" .= [object ["hIndex" .= h] | h <- p.hIndexes]
    ]
