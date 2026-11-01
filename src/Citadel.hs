module Citadel (run) where

import Citadel.App (Env (..), runApp)
import Citadel.Config (Config (..), loadConfig)
import Citadel.Db (acquirePool)
import Citadel.Pipeline.Ingest (ingestHourly)
import Citadel.Telemetry (logInfo, withTelemetry)
import Citadel.Web.Server (application)
import Control.Exception (bracket)
import Data.Text qualified as Text
import Hasql.Pool qualified as Pool
import Network.HTTP.Client.TLS (newTlsManager)
import Network.Wai.Handler.Warp qualified as Warp
import OpenTelemetry.Instrumentation.Wai (newOpenTelemetryWaiMiddleware)
import System.IO (BufferMode (..), hSetBuffering, stdout)
import UnliftIO.Async (withAsync)

run :: IO ()
run = do
  hSetBuffering stdout LineBuffering
  config <- loadConfig
  withTelemetry $
    bracket (acquirePool config.databaseUrl) Pool.release $ \pool -> do
      http <- newTlsManager
      let env = Env {envPool = pool, envHttp = http, envS2ApiKey = config.s2ApiKey}
      tracing <- newOpenTelemetryWaiMiddleware
      withAsync (runApp env ingestHourly) $ \_ -> do
        logInfo ("Listening on http://localhost:" <> Text.pack (show config.httpPort))
        Warp.run config.httpPort (tracing (application env))
