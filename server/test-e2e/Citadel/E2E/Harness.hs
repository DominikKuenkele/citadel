module Citadel.E2E.Harness
  ( Citadel (..),
    withCitadel,
    Response (..),
    get,
    getAccepting,
    putBytes,
    sendJson,
    withToken,
    sendWithToken,
    putBytesWithToken,
    fields,
    newTopic,
    addSeed,
    header,
    has,
    appearsBefore,
    titles,
    showText,
    eventually,
    runApp',
    exec,
    queryText,
    Fixture (..),
    fixture,
    insertPaper,
    lit,
  )
where

import Citadel.App (App, Env (..), newCache, runApp)
import Citadel.Db (acquirePool)
import Citadel.Domain.AclId (parseAclId)
import Citadel.Domain.Venue (venueKey)
import Citadel.E2E.Upstream (Upstream, newUpstream, upstreamApp)
import Citadel.Sources.Http (Endpoint (..))
import Citadel.Sources.Lane (Pacing (..))
import Citadel.Sources.OpenAlex qualified as OpenAlex
import Citadel.Sources.SemanticScholar qualified as SemanticScholar
import Citadel.Web.Server (application)
import Control.Concurrent (threadDelay)
import Control.Exception (bracket, throwIO)
import Data.Aeson qualified as Aeson
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString.Lazy qualified as LBS
import Data.CaseInsensitive qualified as CI
import Data.Foldable (for_, toList)
import Data.Int (Int64)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (decodeUtf8Lenient, encodeUtf8)
import Data.Time (Day)
import Data.Time.Format.ISO8601 (iso8601Show)
import Hasql.Decoders qualified as Decoders
import Hasql.Encoders qualified as Encoders
import Hasql.Pool (Pool)
import Hasql.Pool qualified as Pool
import Hasql.Session qualified as Session
import Hasql.Statement qualified as Statement
import Network.HTTP.Client (Manager, RequestBody (..), defaultManagerSettings, httpLbs, method, newManager, parseRequest, requestBody, requestHeaders, responseBody, responseHeaders, responseStatus)
import Network.HTTP.Types (RequestHeaders, statusCode)
import Network.Wai.Handler.Warp qualified as Warp
import System.Environment (lookupEnv)
import System.FilePath ((</>))
import System.IO.Temp (withSystemTempDirectory)
import Test.Hspec (expectationFailure)

data Citadel = Citadel
  { port :: Int,
    env :: Env,
    upstream :: Upstream,
    manager :: Manager
  }

withCitadel :: (Citadel -> IO ()) -> IO ()
withCitadel test = do
  url <- maybe "postgres://citadel:citadel@localhost:5432/citadel_test" Text.pack <$> lookupEnv "TEST_DATABASE_URL"
  bracket (acquirePool url) Pool.release $ \pool -> do
    resetDatabase pool
    upstream <- newUpstream
    manager <- newManager defaultManagerSettings
    withSystemTempDirectory "citadel-pdfs" $ \pdfDir -> withSystemTempDirectory "citadel-web" $ \webDir -> do
      writeFile (webDir </> "index.html") "<!doctype html><title>Citadel client</title>"
      writeFile (webDir </> "robots.txt") "User-agent: *"
      Warp.testWithApplication (pure (upstreamApp upstream)) $ \upstreamPort -> do
        let base = "http://localhost:" <> Text.pack (show upstreamPort)
        semanticScholar <- SemanticScholar.newClient manager base "test-key" (Pacing {gap = 0, pause = 0.05, longestPause = 0.2, retryDelay = 0.01})
        cache <- newCache
        let env = Env {envPool = pool, envArxiv = Endpoint manager base, envAnthology = Endpoint manager base, envArxivPdf = Endpoint manager base, envEmbedder = Endpoint manager base, envRenderer = Endpoint manager base, envSemanticScholar = semanticScholar, envOpenAlex = OpenAlex.newClient manager base "test-key", envDevUser = Nothing, envImportLimit = Nothing, envCitationRefresh = True, envPdfDir = pdfDir, envWebDir = webDir, envCache = cache}
        Warp.testWithApplication (pure (application env)) $ \port -> test Citadel {port, env, upstream, manager}

-- Work a test left running in the background, like the lookup a new seed starts, can still
-- hold the tables, and Postgres may then abort the reset to break the deadlock.
resetDatabase :: Pool -> IO ()
resetDatabase pool = attempt (5 :: Int)
  where
    attempt left =
      Pool.use pool (Session.script reset) >>= \case
        Left e | left > 0 && "40P01" `Text.isInfixOf` Text.pack (show e) -> threadDelay 200000 >> attempt (left - 1)
        Left e -> throwIO e
        Right () -> pure ()

-- The venue tiers keep the defaults from their migration; tests rate other venues only.
reset :: Text
reset =
  "truncate papers, users, topics, topic_seeds, library_entries, library_changes, score_weights, source_states, venues, venue_aliases, pipeline_runs, removed_papers restart identity cascade;\
  \ alter sequence paper_file_revisions restart;\
  \ delete from venue_tiers where venue not in ('acl', 'emnlp', 'naacl', 'tacl', 'cl', 'eacl', 'aacl', 'coling', 'findings', 'conll');"

data Response = Response
  { status :: Int,
    headers :: [(Text, Text)],
    body :: Text,
    bytes :: LBS.ByteString
  }
  deriving stock (Show)

get :: Citadel -> Maybe Text -> Text -> IO Response
get c user path = sendBody c user "GET" path [] (RequestBodyBS "")

getAccepting :: Citadel -> Text -> Text -> IO Response
getAccepting c path accept = sendBody c Nothing "GET" path [("Accept", encodeUtf8 accept)] (RequestBodyBS "")

putBytes :: Citadel -> Maybe Text -> Text -> LBS.ByteString -> IO Response
putBytes c user path content = sendBody c user "PUT" path [("Content-Type", "application/octet-stream")] (RequestBodyLBS content)

sendJson :: Citadel -> Maybe Text -> Text -> Text -> LBS.ByteString -> IO Response
sendJson c user verb path content = sendBody c user verb path [("Content-Type", "application/json")] (RequestBodyLBS content)

header :: Text -> Response -> Maybe Text
header name response = lookup (Text.toLower name) [(Text.toLower k, v) | (k, v) <- response.headers]

withToken :: Citadel -> Maybe Text -> Text -> Text -> IO Response
withToken c user token path = sendBody c user "GET" path [("Authorization", encodeUtf8 ("Bearer " <> token))] (RequestBodyBS "")

sendWithToken :: Citadel -> Text -> Text -> Text -> LBS.ByteString -> IO Response
sendWithToken c token verb path content =
  sendBody c Nothing verb path [("Authorization", encodeUtf8 ("Bearer " <> token)), ("Content-Type", "application/json")] (RequestBodyLBS content)

putBytesWithToken :: Citadel -> Text -> Text -> LBS.ByteString -> IO Response
putBytesWithToken c token path content =
  sendBody c Nothing "PUT" path [("Authorization", encodeUtf8 ("Bearer " <> token)), ("Content-Type", "application/octet-stream")] (RequestBodyLBS content)

fields :: [(Aeson.Key, Text)] -> LBS.ByteString
fields = Aeson.encode . Aeson.object . map (fmap Aeson.String)

newTopic :: Citadel -> Maybe Text -> Text -> IO Text
newTopic c user name = do
  _ <- sendJson c user "POST" "/api/topics" (fields [("name", name)])
  queryText c ("select id::text from topics where name = " <> lit name)

addSeed :: Citadel -> Maybe Text -> Text -> Text -> IO Response
addSeed c user topicId ref = sendJson c user "POST" ("/api/topics/" <> topicId <> "/seeds") (fields [("paper", ref)])

sendBody :: Citadel -> Maybe Text -> Text -> Text -> RequestHeaders -> RequestBody -> IO Response
sendBody c user verb path contentHeaders content = do
  base <- parseRequest ("http://localhost:" <> show c.port <> Text.unpack path)
  let request =
        base
          { method = encodeUtf8 verb,
            requestHeaders = [("X-authentik-uid", encodeUtf8 u) | Just u <- [user]] <> contentHeaders,
            requestBody = content
          }
  response <- httpLbs request c.manager
  pure
    Response
      { status = statusCode (responseStatus response),
        headers = [(decodeUtf8Lenient (CI.original k), decodeUtf8Lenient v) | (k, v) <- responseHeaders response],
        body = decodeUtf8Lenient (LBS.toStrict (responseBody response)),
        bytes = responseBody response
      }

has :: Text -> Response -> Bool
has needle response = needle `Text.isInfixOf` response.body

appearsBefore :: Text -> Text -> Response -> Bool
appearsBefore first second response = case (offset first, offset second) of
  (Just a, Just b) -> a < b
  _ -> False
  where
    offset needle = let (prefix, rest) = Text.breakOn needle response.body in if Text.null rest then Nothing else Just (Text.length prefix)

titles :: Response -> [Text]
titles response = case Aeson.decodeStrict (encodeUtf8 response.body) of
  Just (Aeson.Object page) | Just (Aeson.Array papers) <- KeyMap.lookup "papers" page -> [t | Aeson.Object paper <- toList papers, Just (Aeson.String t) <- [KeyMap.lookup "title" paper]]
  _ -> []

showText :: (Show a) => a -> Text
showText = Text.pack . show

eventually :: IO Bool -> IO ()
eventually check = go (100 :: Int)
  where
    go 0 = expectationFailure "timed out waiting for the condition"
    go n = check >>= \done -> if done then pure () else threadDelay 100000 >> go (n - 1)

runApp' :: Citadel -> App a -> IO a
runApp' c = runApp c.env

exec :: Citadel -> Text -> IO ()
exec c sql = use c.env.envPool (Session.script sql)

queryText :: Citadel -> Text -> IO Text
queryText c sql =
  fromMaybe ""
    <$> use
      c.env.envPool
      (Session.statement () (Statement.preparable sql Encoders.noParams (Decoders.singleRow (Decoders.column (Decoders.nullable Decoders.text)))))

use :: Pool -> Session.Session a -> IO a
use pool session = Pool.use pool session >>= either throwIO pure

data Fixture = Fixture
  { arxivId :: Maybe Text,
    aclId :: Maybe Text,
    title :: Text,
    authors :: [Text],
    publishedOn :: Day,
    embedding :: Maybe [Float],
    embeddingModel :: Maybe Text,
    citations :: Int,
    s2Venue :: Maybe Text,
    venue :: Maybe Text
  }

fixture :: Text -> Day -> Fixture
fixture title publishedOn =
  Fixture
    { arxivId = Nothing,
      aclId = Nothing,
      title,
      authors = ["Ada Lovelace"],
      publishedOn,
      embedding = Nothing,
      embeddingModel = Nothing,
      citations = 0,
      s2Venue = Nothing,
      venue = Nothing
    }

insertPaper :: Citadel -> Fixture -> IO Int64
insertPaper c f = do
  id' <-
    queryText c $
      "insert into papers (arxiv_id, acl_id, s2_corpus_id, title, abstract, authors, published_on, s2_citation_count, citation_count, s2_venue, venue_key, venue, enriched_at) values ("
        <> Text.intercalate
          ", "
          [ maybe "null" lit f.arxivId,
            maybe "null" lit f.aclId,
            "(select coalesce(max(s2_corpus_id), 0) + 1 from papers)",
            lit f.title,
            lit ("Abstract of " <> f.title),
            "array[" <> Text.intercalate ", " (map lit f.authors) <> "]::text[]",
            lit (Text.pack (iso8601Show f.publishedOn)) <> "::date",
            Text.pack (show f.citations),
            Text.pack (show f.citations),
            maybe "null" lit f.s2Venue,
            maybe "null" lit (venueKey mempty (f.aclId >>= parseAclId) f.venue f.s2Venue Nothing Nothing),
            maybe "null" lit f.venue,
            "now()"
          ]
        <> ") returning id::text"
  for_ f.embedding $ \e ->
    exec c $
      "insert into paper_embeddings (paper_id, model, embedding) values ("
        <> Text.intercalate ", " [id', lit (fromMaybe "fake-embedder" f.embeddingModel), lit ("[" <> Text.intercalate "," (map (Text.pack . show) e) <> "]") <> "::vector"]
        <> ")"
  pure (read (Text.unpack id'))

lit :: Text -> Text
lit t = "'" <> Text.replace "'" "''" t <> "'"
