module Citadel.Sources.OpenAlex
  ( Client,
    newClient,
    batchLimit,
    Work (..),
    fetchWorks,
    fetchHIndexes,
    refsFor,
    parseWorks,
    parseHIndexes,
  )
where

import Citadel.Domain.AclId (aclIdText, parseAclId)
import Citadel.Domain.ArxivId (arxivIdText, parseArxivId)
import Citadel.Domain.Paper (PaperIds (..))
import Citadel.Sources.Http (send)
import Citadel.Telemetry (traced)
import Control.Exception (throwIO)
import Control.Monad (join)
import Data.Aeson (Value, withObject, (.!=), (.:), (.:?))
import Data.Aeson qualified as Aeson
import Data.Aeson.Types (Parser, parseEither)
import Data.Bifunctor (first)
import Data.ByteString.Lazy qualified as LBS
import Data.Int (Int32)
import Data.List (nub)
import Data.Maybe (catMaybes, fromMaybe, mapMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (encodeUtf8)
import Network.HTTP.Client (Manager, parseRequest, setQueryString)

data Client = Client
  { manager :: Manager,
    baseUrl :: Text,
    apiKey :: Text
  }

newClient :: Manager -> Text -> Text -> Client
newClient = Client

-- OpenAlex combines at most 100 values in one filter; a list request of that size is
-- paid from the free daily credit.
batchLimit :: Int
batchLimit = 100

-- `refs` are the identifiers the work answers to: its DOI, and the arXiv, Anthology and DOI
-- links among its locations, as "arxiv:…", "acl:…" and "doi:…".
data Work = Work
  { workId :: Text,
    refs :: [Text],
    citationCount :: Int32,
    venue :: Maybe Text,
    -- OpenAlex's stable id of the venue (its source), which names don't have across years.
    sourceId :: Maybe Text,
    authorIds :: [Maybe Text]
  }
  deriving stock (Eq, Show)

-- How a paper is asked about, and the refs an answer must carry to be this paper. arXiv
-- papers are asked by their arXiv DOI, others by their DOI; OpenAlex files a preprint under
-- its published version's DOI once there is one, so the answer is matched by refs, not by
-- the DOI asked for. DOIs with a separator of the filter syntax in them can't be asked for.
refsFor :: PaperIds -> Maybe Text -> Maybe (Text, [Text])
refsFor ids doi = case (ids.arxivId, doi) of
  (Just arxivId, _) -> Just ("10.48550/arxiv." <> Text.toLower (arxivIdText arxivId), keys)
  (Nothing, Just d) | not (Text.any (`elem` [',', '|']) d) -> Just (d, keys)
  _ -> Nothing
  where
    keys =
      ["arxiv:" <> arxivIdText a | Just a <- [ids.arxivId]]
        <> ["doi:" <> d | Just d <- [doi]]
        <> ["acl:" <> aclIdText a | Just a <- [ids.aclId]]

fetchWorks :: Client -> [Text] -> IO [Work]
fetchWorks _ [] = pure []
fetchWorks client dois = traced "openalex.works" $ do
  body <- get client "/works" [("filter", "doi:" <> Text.intercalate "|" dois), ("per-page", "100"), ("select", "id,doi,cited_by_count,primary_location,locations,authorships")]
  either (throwIO . userError . Text.unpack) pure (parseWorks body)

-- The h-index of each author id OpenAlex knows, in requests of at most 100 authors.
fetchHIndexes :: Client -> [Text] -> IO [(Text, Int32)]
fetchHIndexes client authorIds = traced "openalex.authors" $ concat <$> traverse fetchChunk (chunks (nub authorIds))
  where
    fetchChunk ids = do
      body <- get client "/authors" [("filter", "ids.openalex:" <> Text.intercalate "|" ids), ("per-page", "100"), ("select", "id,summary_stats")]
      either (throwIO . userError . Text.unpack) pure (parseHIndexes body)
    chunks [] = []
    chunks xs = let (chunk, rest) = splitAt batchLimit xs in chunk : chunks rest

get :: Client -> Text -> [(Text, Text)] -> IO LBS.ByteString
get client path params = do
  request <- parseRequest (Text.unpack (client.baseUrl <> path))
  send client.manager (setQueryString [(encodeUtf8 k, Just (encodeUtf8 v)) | (k, v) <- params <> [("api_key", client.apiKey)]] request)

parseWorks :: LBS.ByteString -> Either Text [Work]
parseWorks body = first Text.pack (Aeson.eitherDecode body >>= parseEither (withObject "works" (\o -> o .: "results" >>= traverse work)))

parseHIndexes :: LBS.ByteString -> Either Text [(Text, Int32)]
parseHIndexes body = first Text.pack (Aeson.eitherDecode body >>= parseEither (withObject "authors" (\o -> catMaybes <$> (o .: "results" >>= traverse author))))
  where
    author = withObject "author" $ \a -> do
      authorId <- shortId <$> a .: "id"
      hIndex <- a .:? "summary_stats" >>= fmap join . traverse (.:? "h_index")
      pure ((authorId,) <$> hIndex)

work :: Value -> Parser Work
work = withObject "work" $ \w -> do
  workId <- shortId <$> w .: "id"
  doi <- w .:? "doi"
  citationCount <- w .:? "cited_by_count" .!= 0
  primary <- w .:? "primary_location"
  (venue, sourceId) <- maybe (pure (Nothing, Nothing)) (withObject "location" publishedSource) primary
  urls <- w .:? "locations" .!= [] >>= fmap concat . traverse (withObject "location" (\l -> catMaybes <$> sequence [l .:? "landing_page_url", l .:? "pdf_url"]))
  authorIds <- w .:? "authorships" .!= [] >>= traverse (withObject "authorship" (\a -> a .: "author" >>= withObject "author" (\au -> fmap shortId <$> au .:? "id")))
  pure Work {workId, refs = nub (mapMaybe refOf (maybe id (:) doi urls)), citationCount, venue, sourceId, authorIds}
  where
    -- A repository like arXiv is where a paper is posted, not where it was published.
    publishedSource l =
      l .:? "source" >>= \case
        Nothing -> pure (Nothing, Nothing)
        Just source -> flip (withObject "source") source $ \s -> do
          kind <- s .:? "type"
          if kind == Just ("repository" :: Text)
            then pure (Nothing, Nothing)
            else (,) <$> s .:? "display_name" <*> (fmap shortId <$> s .:? "id")

-- The ref a location URL or DOI stands for.
refOf :: Text -> Maybe Text
refOf url
  | Just d <- stripAny ["https://doi.org/", "http://doi.org/", "https://dx.doi.org/"] url =
      Just (maybe ("doi:" <> Text.toLower d) (("arxiv:" <>) . arxivIdText) (Text.stripPrefix "10.48550/arxiv." (Text.toLower d) >>= parseArxivId))
  | Just rest <- stripAny ["http://arxiv.org/abs/", "https://arxiv.org/abs/", "http://arxiv.org/pdf/", "https://arxiv.org/pdf/"] url =
      ("arxiv:" <>) . arxivIdText <$> parseArxivId (stripSuffix ".pdf" rest)
  | Just rest <- stripAny ["https://aclanthology.org/", "http://aclanthology.org/"] url =
      ("acl:" <>) . aclIdText <$> parseAclId (stripSuffix ".pdf" (Text.dropWhileEnd (== '/') rest))
  | otherwise = Nothing
  where
    stripAny prefixes t = case mapMaybe (`Text.stripPrefix` t) prefixes of
      r : _ -> Just r
      [] -> Nothing
    stripSuffix suffix t = fromMaybe t (Text.stripSuffix suffix t)

shortId :: Text -> Text
shortId = snd . Text.breakOnEnd "/"
