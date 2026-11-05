-- Runs the real application against the citadel_test database (see `task test:e2e`)
-- and a fake of its upstream sources, and talks to it over HTTP like a browser behind
-- the auth proxy would.
module Citadel.E2E.Harness
  ( Citadel (..),
    withCitadel,
    Response (..),
    get,
    post,
    delete,
    putBytes,
    sendJson,
    header,
    has,
    appearsBefore,
    cards,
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

import Citadel.App (App, Env (..), runApp)
import Citadel.Db (acquirePool)
import Citadel.Domain.AclId (parseAclId)
import Citadel.Domain.Venue (venueKey)
import Citadel.E2E.Upstream (Upstream, newUpstream, upstreamApp)
import Citadel.Sources.Http (Endpoint (..))
import Citadel.Sources.OpenAlex qualified as OpenAlex
import Citadel.Sources.SemanticScholar qualified as SemanticScholar
import Citadel.Web.Server (application)
import Control.Concurrent (threadDelay)
import Control.Exception (bracket, throwIO)
import Data.ByteString.Lazy qualified as LBS
import Data.CaseInsensitive qualified as CI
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
import Network.HTTP.Types.URI (renderSimpleQuery)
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
    use pool (Session.script reset)
    upstream <- newUpstream
    manager <- newManager defaultManagerSettings
    withSystemTempDirectory "citadel-pdfs" $ \pdfDir -> withSystemTempDirectory "citadel-web" $ \webDir -> do
      -- Stands in for the built client: its page and one of its files.
      writeFile (webDir </> "index.html") "<!doctype html><title>Citadel client</title>"
      writeFile (webDir </> "robots.txt") "User-agent: *"
      Warp.testWithApplication (pure (upstreamApp upstream)) $ \upstreamPort -> do
        let base = "http://localhost:" <> Text.pack (show upstreamPort)
        semanticScholar <- SemanticScholar.newClient manager base "test-key"
        let env = Env {envPool = pool, envArxiv = Endpoint manager base, envAnthology = Endpoint manager base, envArxivPdf = Endpoint manager base, envEmbedder = Endpoint manager base, envSemanticScholar = semanticScholar, envOpenAlex = OpenAlex.newClient manager base "test-key", envDevUser = Nothing, envImportLimit = Nothing, envPdfDir = pdfDir, envWebDir = webDir}
        Warp.testWithApplication (pure (application env)) $ \port -> test Citadel {port, env, upstream, manager}

-- The venue tiers keep the defaults from their migration; tests rate other venues only.
reset :: Text
reset =
  "truncate papers, users, topics, topic_seeds, library_entries, score_weights, source_states, venues, venue_aliases, pipeline_runs restart identity cascade;\
  \ alter sequence paper_file_revisions restart;\
  \ delete from venue_tiers where venue not in ('acl', 'emnlp', 'naacl', 'tacl', 'cl', 'eacl', 'aacl', 'coling', 'findings', 'conll');"

data Response = Response
  { status :: Int,
    headers :: [(Text, Text)],
    body :: Text,
    bytes :: LBS.ByteString
  }
  deriving stock (Show)

-- `user` is who the auth proxy says is signed in; Nothing sends no identity at all.
get :: Citadel -> Maybe Text -> Text -> IO Response
get c user path = send c user "GET" path []

post :: Citadel -> Maybe Text -> Text -> [(Text, Text)] -> IO Response
post c user = send c user "POST"

delete :: Citadel -> Maybe Text -> Text -> IO Response
delete c user path = send c user "DELETE" path []

-- A request body that isn't a form, like an uploaded file.
putBytes :: Citadel -> Maybe Text -> Text -> LBS.ByteString -> IO Response
putBytes c user path content = sendBody c user "PUT" path [("Content-Type", "application/octet-stream")] (RequestBodyLBS content)

sendJson :: Citadel -> Maybe Text -> Text -> Text -> LBS.ByteString -> IO Response
sendJson c user verb path content = sendBody c user verb path [("Content-Type", "application/json")] (RequestBodyLBS content)

header :: Text -> Response -> Maybe Text
header name response = lookup (Text.toLower name) [(Text.toLower k, v) | (k, v) <- response.headers]

send :: Citadel -> Maybe Text -> Text -> Text -> [(Text, Text)] -> IO Response
send c user verb path form =
  sendBody c user verb path [("Content-Type", "application/x-www-form-urlencoded") | not (null form)] (RequestBodyBS (renderSimpleQuery False [(encodeUtf8 k, encodeUtf8 v) | (k, v) <- form]))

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

-- Whether the first text shows up earlier on the page than the second.
appearsBefore :: Text -> Text -> Response -> Bool
appearsBefore first second response = case (offset first, offset second) of
  (Just a, Just b) -> a < b
  _ -> False
  where
    offset needle = let (prefix, rest) = Text.breakOn needle response.body in if Text.null rest then Nothing else Just (Text.length prefix)

-- How many paper cards the page shows.
cards :: Response -> Int
cards response = Text.count "<article" response.body

showText :: (Show a) => a -> Text
showText = Text.pack . show

-- Waits up to ten seconds for work the app does after responding, like a seed's lookup.
eventually :: IO Bool -> IO ()
eventually check = go (100 :: Int)
  where
    go 0 = expectationFailure "timed out waiting for the condition"
    go n = check >>= \done -> if done then pure () else threadDelay 100000 >> go (n - 1)

runApp' :: Citadel -> App a -> IO a
runApp' c = runApp c.env

exec :: Citadel -> Text -> IO ()
exec c sql = use c.env.envPool (Session.script sql)

-- The first column of the first row as text, or "" for NULL.
queryText :: Citadel -> Text -> IO Text
queryText c sql =
  fromMaybe ""
    <$> use
      c.env.envPool
      (Session.statement () (Statement.preparable sql Encoders.noParams (Decoders.singleRow (Decoders.column (Decoders.nullable Decoders.text)))))

use :: Pool -> Session.Session a -> IO a
use pool session = Pool.use pool session >>= either throwIO pure

-- A stored paper as the pipeline would leave it once enriched.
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
      "insert into papers (arxiv_id, acl_id, s2_corpus_id, title, abstract, authors, published_on, embedding, embedding_model, s2_citation_count, citation_count, s2_venue, venue_key, venue, enriched_at) values ("
        <> Text.intercalate
          ", "
          [ maybe "null" lit f.arxivId,
            maybe "null" lit f.aclId,
            "(select coalesce(max(s2_corpus_id), 0) + 1 from papers)",
            lit f.title,
            lit ("Abstract of " <> f.title),
            "array[" <> Text.intercalate ", " (map lit f.authors) <> "]::text[]",
            lit (Text.pack (iso8601Show f.publishedOn)) <> "::date",
            maybe "null" (\e -> lit ("[" <> Text.intercalate "," (map (Text.pack . show) e) <> "]") <> "::vector") f.embedding,
            maybe "null" lit f.embeddingModel,
            Text.pack (show f.citations),
            Text.pack (show f.citations),
            maybe "null" lit f.s2Venue,
            maybe "null" lit (venueKey mempty (f.aclId >>= parseAclId) f.s2Venue Nothing Nothing),
            maybe "null" lit f.venue,
            "now()"
          ]
        <> ") returning id::text"
  pure (read (Text.unpack id'))

lit :: Text -> Text
lit t = "'" <> Text.replace "'" "''" t <> "'"
