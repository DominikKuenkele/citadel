module Citadel (run) where

import Citadel.App (Env (..), newCache, runApp)
import Citadel.Config (Config (..), loadConfig)
import Citadel.Db (acquirePool)
import Citadel.Pipeline.Ingest (backfill, rederive, runWorkers, watchWork)
import Citadel.Pipeline.Papers (loadMemory)
import Citadel.Pipeline.Status (keepStatsFresh)
import Citadel.Sources.Http (Endpoint (..))
import Citadel.Sources.OpenAlex qualified as OpenAlex
import Citadel.Sources.SemanticScholar qualified as SemanticScholar
import Citadel.Telemetry (httpMetrics, logError, logInfo, withTelemetry)
import Citadel.Web.Headers (securityHeaders)
import Citadel.Web.Json (openApi)
import Citadel.Web.Server (application)
import Control.Exception (SomeException, bracket, displayException)
import Control.Monad (when)
import Data.ByteString qualified as BS
import Data.Text qualified as Text
import Data.Time.Format.ISO8601 (iso8601ParseM)
import Data.Yaml qualified as Yaml
import Hasql.Pool qualified as Pool
import Network.HTTP.Client (defaultManagerSettings, httpNoBody, newManager, parseRequest, responseStatus)
import Network.HTTP.Client.TLS (newTlsManager)
import Network.HTTP.Types (statusCode)
import Network.Wai qualified as Wai
import Network.Wai.Handler.Warp qualified as Warp
import OpenTelemetry.Instrumentation.Wai (newOpenTelemetryWaiMiddleware)
import System.Environment (getArgs, lookupEnv)
import System.Exit (die, exitSuccess)
import System.IO (BufferMode (..), hSetBuffering, stdout)
import UnliftIO.Async (withAsync)

run :: IO ()
run = do
  hSetBuffering stdout LineBuffering
  getArgs >>= \case
    [] -> serve
    ["backfill"] -> withEnv $ \_ env -> runApp env (backfill Nothing)
    ["backfill", day] | Just since <- iso8601ParseM day -> withEnv $ \_ env -> runApp env (backfill (Just since))
    ["rederive"] -> withEnv $ \_ env -> runApp env rederive
    ["openapi"] -> BS.putStr (Yaml.encode openApi)
    -- For the container's health check, whose image has no HTTP client of its own.
    ["healthcheck"] -> healthcheck
    _ -> die "usage: citadel [backfill [YYYY-MM-DD] | rederive | openapi | healthcheck]"

healthcheck :: IO ()
healthcheck = do
  port <- maybe "8080" id <$> lookupEnv "PORT"
  manager <- newManager defaultManagerSettings
  request <- parseRequest ("http://localhost:" <> port <> "/api/health")
  status <- statusCode . responseStatus <$> httpNoBody request manager
  if status == 200 then exitSuccess else die ("health: " <> show status)

serve :: IO ()
serve = withEnv $ \config env -> do
  tracing <- newOpenTelemetryWaiMiddleware
  withAsync (runApp env runWorkers) $ \_ -> withAsync (runApp env loadMemory) $ \_ -> withAsync (runApp env keepStatsFresh) $ \_ -> do
    logInfo ("Listening on http://localhost:" <> Text.pack (show config.httpPort))
    watchWork env
    let settings = Warp.setPort config.httpPort (Warp.setOnException failed Warp.defaultSettings)
    Warp.runSettings settings (tracing (httpMetrics (securityHeaders config.webDir (application env))))

-- What a handler didn't expect, a bug or an outage, which Warp alone would only print.
failed :: Maybe Wai.Request -> SomeException -> IO ()
failed _ problem = when (Warp.defaultShouldDisplayException problem) (logError ("Request failed: " <> Text.pack (displayException problem)))

withEnv :: (Config -> Env -> IO a) -> IO a
withEnv action = do
  config <- loadConfig
  withTelemetry $
    bracket (acquirePool config.databaseUrl) Pool.release $ \pool -> do
      http <- newTlsManager
      semanticScholar <- SemanticScholar.newClient http "https://api.semanticscholar.org" config.s2ApiKey SemanticScholar.pacing
      cache <- newCache
      action
        config
        Env
          { envPool = pool,
            envArxiv = Endpoint http "https://oaipmh.arxiv.org",
            envAnthology = Endpoint http "https://aclanthology.org",
            envArxivPdf = Endpoint http "https://arxiv.org",
            envEmbedder = Endpoint http config.embedderUrl,
            envRenderer = Endpoint http config.rendererUrl,
            envSemanticScholar = semanticScholar,
            envOpenAlex = OpenAlex.newClient http "https://api.openalex.org" config.oaApiKey,
            envDevUser = config.devUser,
            envImportLimit = config.importLimit,
            envCitationRefresh = config.citationRefresh,
            envPdfDir = config.pdfDir,
            envWebDir = config.webDir,
            envCache = cache
          }
