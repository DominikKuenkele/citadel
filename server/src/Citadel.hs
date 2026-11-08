module Citadel (run) where

import Citadel.App (Env (..), runApp)
import Citadel.Config (Config (..), loadConfig)
import Citadel.Db (acquirePool)
import Citadel.Pipeline.Ingest (backfill, runWorkers)
import Citadel.Sources.Http (Endpoint (..))
import Citadel.Sources.OpenAlex qualified as OpenAlex
import Citadel.Sources.SemanticScholar qualified as SemanticScholar
import Citadel.Telemetry (logInfo, withTelemetry)
import Citadel.Web.Headers (securityHeaders)
import Citadel.Web.Json (openApi)
import Citadel.Web.Server (application)
import Control.Exception (bracket)
import Data.ByteString qualified as BS
import Data.Text qualified as Text
import Data.Time.Format.ISO8601 (iso8601ParseM)
import Data.Yaml qualified as Yaml
import Hasql.Pool qualified as Pool
import Network.HTTP.Client.TLS (newTlsManager)
import Network.Wai.Handler.Warp qualified as Warp
import OpenTelemetry.Instrumentation.Wai (newOpenTelemetryWaiMiddleware)
import System.Environment (getArgs)
import System.Exit (die)
import System.IO (BufferMode (..), hSetBuffering, stdout)
import UnliftIO.Async (withAsync)

run :: IO ()
run = do
  hSetBuffering stdout LineBuffering
  getArgs >>= \case
    [] -> serve
    ["backfill"] -> withEnv $ \_ env -> runApp env (backfill Nothing)
    ["backfill", day] | Just since <- iso8601ParseM day -> withEnv $ \_ env -> runApp env (backfill (Just since))
    -- The API's OpenAPI description, which the client's types are generated from.
    ["openapi"] -> BS.putStr (Yaml.encode openApi)
    _ -> die "usage: citadel [backfill [YYYY-MM-DD] | openapi]"

serve :: IO ()
serve = withEnv $ \config env -> do
  tracing <- newOpenTelemetryWaiMiddleware
  withAsync (runApp env runWorkers) $ \_ -> do
    logInfo ("Listening on http://localhost:" <> Text.pack (show config.httpPort))
    Warp.run config.httpPort (tracing (securityHeaders config.webDir (application env)))

withEnv :: (Config -> Env -> IO a) -> IO a
withEnv action = do
  config <- loadConfig
  withTelemetry $
    bracket (acquirePool config.databaseUrl) Pool.release $ \pool -> do
      http <- newTlsManager
      semanticScholar <- SemanticScholar.newClient http "https://api.semanticscholar.org" config.s2ApiKey
      action
        config
        Env
          { envPool = pool,
            envArxiv = Endpoint http "https://oaipmh.arxiv.org",
            envAnthology = Endpoint http "https://aclanthology.org",
            envArxivPdf = Endpoint http "https://arxiv.org",
            envEmbedder = Endpoint http config.embedderUrl,
            envSemanticScholar = semanticScholar,
            envOpenAlex = OpenAlex.newClient http "https://api.openalex.org" config.oaApiKey,
            envDevUser = config.devUser,
            envImportLimit = config.importLimit,
            envPdfDir = config.pdfDir,
            envWebDir = config.webDir
          }
