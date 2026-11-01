module Citadel.Telemetry
  ( withTelemetry,
    traced,
    setHttpRoute,
    logInfo,
    logError,
  )
where

import Control.Monad (forM_, void)
import Control.Monad.IO.Class (MonadIO, liftIO)
import Control.Monad.IO.Unlift (MonadUnliftIO)
import Data.Text (Text)
import Data.Text.IO qualified as Text
import GHC.Stack (HasCallStack)
import OpenTelemetry.Context (lookupSpan)
import OpenTelemetry.Context.ThreadLocal (getContext)
import OpenTelemetry.Log qualified as Log
import OpenTelemetry.SDK (withOpenTelemetry)
import OpenTelemetry.Trace.Core qualified as Trace
import System.Environment (lookupEnv, setEnv)

-- The SDK reads its configuration only from OTEL_* variables, so the service name
-- default has to go through the environment as well.
withTelemetry :: IO a -> IO a
withTelemetry action = do
  lookupEnv "OTEL_SERVICE_NAME" >>= maybe (setEnv "OTEL_SERVICE_NAME" "citadel") (const (pure ()))
  withOpenTelemetry (const action)

traced :: (MonadUnliftIO m, HasCallStack) => Text -> m a -> m a
traced name action = do
  provider <- Trace.getGlobalTracerProvider
  Trace.inSpan (Trace.makeTracer provider "citadel" Trace.tracerOptions) name Trace.defaultSpanArguments action

-- The WAI middleware only knows the raw path; it renames its request span to
-- "METHOD route" once a handler sets this attribute.
setHttpRoute :: (MonadIO m) => Text -> m ()
setHttpRoute route = do
  context <- getContext
  forM_ (lookupSpan context) $ \requestSpan ->
    Trace.addAttribute requestSpan "http.route" route

logInfo :: (MonadIO m) => Text -> m ()
logInfo = emit Log.Info "INFO"

logError :: (MonadIO m) => Text -> m ()
logError = emit Log.Error "ERROR"

emit :: (MonadIO m) => Log.SeverityNumber -> Text -> Text -> m ()
emit severity label message = liftIO $ do
  Text.putStrLn (label <> " " <> message)
  provider <- Log.getGlobalLoggerProvider
  void $
    Log.emitLogRecord
      (Log.makeLogger provider "citadel")
      Log.emptyLogRecordArguments
        { Log.severityNumber = Just severity,
          Log.severityText = Just label,
          Log.body = Log.toValue message
        }
