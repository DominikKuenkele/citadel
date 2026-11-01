module Citadel (run) where

import Citadel.App (Env (..))
import Citadel.Config (Config (..), loadConfig)
import Citadel.Db (acquirePool)
import Citadel.Telemetry (logInfo, withTelemetry)
import Citadel.Web.Server (application)
import Control.Exception (bracket)
import Data.Text qualified as Text
import Hasql.Pool qualified as Pool
import Network.Wai.Handler.Warp qualified as Warp
import OpenTelemetry.Instrumentation.Wai (newOpenTelemetryWaiMiddleware)
import System.IO (BufferMode (..), hSetBuffering, stdout)

run :: IO ()
run = do
  hSetBuffering stdout LineBuffering
  config <- loadConfig
  withTelemetry $
    bracket (acquirePool (databaseUrl config)) Pool.release $ \pool -> do
      tracing <- newOpenTelemetryWaiMiddleware
      logInfo ("Listening on http://localhost:" <> Text.pack (show (httpPort config)))
      Warp.run (httpPort config) (tracing (application Env {envPool = pool}))
