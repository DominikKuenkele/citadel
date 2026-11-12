module Citadel.Telemetry
  ( withTelemetry,
    traced,
    tracedCall,
    annotate,
    markFailed,
    carryContext,
    setHttpRoute,
    logInfo,
    logError,
    count,
    Pace (..),
    recordSeconds,
    gauge,
    httpMetrics,
  )
where

import Control.Concurrent.MVar (MVar, modifyMVar, newMVar)
import Control.Exception (bracket)
import Control.Monad (forM_, void)
import Control.Monad.IO.Class (MonadIO, liftIO)
import Data.ByteString qualified as BS
import Data.Int (Int64)
import Data.List (isInfixOf)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (decodeUtf8Lenient)
import Data.Text.IO qualified as Text
import Data.Version (showVersion)
import GHC.Clock (getMonotonicTime)
import GHC.Stack (HasCallStack)
import Network.HTTP.Types (statusCode)
import Network.Wai (Middleware, rawPathInfo, requestMethod, responseStatus)
import OpenTelemetry.Attributes (Attributes, ToAttribute, fromAttribute, lookupAttribute, toAttribute, unsafeAttributesFromListIgnoringLimits)
import OpenTelemetry.Context (lookupSpan)
import OpenTelemetry.Context.ThreadLocal (attachContext, detachContext, getContext)
import OpenTelemetry.Log qualified as Log
import OpenTelemetry.Metric.Core
  ( AdvisoryParameters (..),
    Counter (..),
    Histogram (..),
    Meter (..),
    ObservableResult (..),
    defaultAdvisoryParameters,
    getGlobalMeterProvider,
    getMeter,
  )
import OpenTelemetry.SDK (withOpenTelemetry)
import OpenTelemetry.Trace.Core qualified as Trace
import Paths_citadel (version)
import System.Environment (lookupEnv, setEnv)
import System.IO.Unsafe (unsafePerformIO)
import UnliftIO (MonadUnliftIO, tryAny)

-- The SDK reads its configuration only from OTEL_* variables, so the defaults for the
-- service's name and version have to go through the environment as well.
withTelemetry :: IO a -> IO a
withTelemetry action = do
  lookupEnv "OTEL_SERVICE_NAME" >>= maybe (setEnv "OTEL_SERVICE_NAME" "citadel") (const (pure ()))
  build <- maybe (showVersion version) id . (>>= \v -> if null v then Nothing else Just v) <$> lookupEnv "CITADEL_VERSION"
  resource <- maybe "" id <$> lookupEnv "OTEL_RESOURCE_ATTRIBUTES"
  if "service.version=" `isInfixOf` resource
    then pure ()
    else setEnv "OTEL_RESOURCE_ATTRIBUTES" (concat ([resource <> "," | not (null resource)] <> ["service.version=", build]))
  withOpenTelemetry (const action)

traced :: (MonadUnliftIO m, HasCallStack) => Text -> m a -> m a
traced = inSpanOf Trace.Internal

tracedCall :: (MonadUnliftIO m, HasCallStack) => Text -> m a -> m a
tracedCall = inSpanOf Trace.Client

inSpanOf :: (MonadUnliftIO m, HasCallStack) => Trace.SpanKind -> Text -> m a -> m a
inSpanOf kind name action = do
  provider <- Trace.getGlobalTracerProvider
  Trace.inSpan (Trace.makeTracer provider "citadel" Trace.tracerOptions) name Trace.defaultSpanArguments {Trace.kind} action

annotate :: (MonadIO m, ToAttribute a) => Text -> a -> m ()
annotate key value = do
  context <- getContext
  forM_ (lookupSpan context) (\current -> Trace.addAttribute current key value)

-- A span ends as failed by itself only when its action throws.
markFailed :: (MonadIO m) => Text -> m ()
markFailed why = do
  context <- getContext
  forM_ (lookupSpan context) (\current -> Trace.setStatus current (Trace.Error why))

carryContext :: (MonadIO m) => m (IO a -> IO a)
carryContext = do
  context <- getContext
  pure (\action -> bracket (attachContext context) detachContext (const action))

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

-- Instruments by name, made on first use, once the SDK has set up the provider.
{-# NOINLINE counters #-}
counters :: MVar (Map Text (Counter Int64))
counters = unsafePerformIO (newMVar Map.empty)

{-# NOINLINE histograms #-}
histograms :: MVar (Map Text Histogram)
histograms = unsafePerformIO (newMVar Map.empty)

meter :: IO Meter
meter = getGlobalMeterProvider >>= (`getMeter` "citadel")

instrument :: MVar (Map Text a) -> Text -> (Meter -> IO a) -> IO a
instrument known name make = modifyMVar known $ \made -> case Map.lookup name made of
  Just existing -> pure (made, existing)
  Nothing -> (\new -> (Map.insert name new made, new)) <$> (meter >>= make)

attributes :: [(Text, Text)] -> Attributes
attributes = unsafeAttributesFromListIgnoringLimits . map (fmap toAttribute)

count :: (MonadIO m) => Text -> [(Text, Text)] -> m ()
count name labels = liftIO $ do
  counter <- instrument counters name (\m -> meterCreateCounterInt64 m name Nothing Nothing defaultAdvisoryParameters)
  counterAdd counter 1 (attributes labels)

data Pace = Quick | Slow

recordSeconds :: (MonadIO m) => Pace -> Text -> Double -> [(Text, Text)] -> m ()
recordSeconds pace name seconds labels = liftIO $ do
  let bounds = case pace of
        Quick -> [0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2.5, 5, 10]
        Slow -> [0.1, 0.5, 1, 5, 10, 30, 60, 300, 900, 3600]
      buckets = defaultAdvisoryParameters {advisoryExplicitBucketBoundaries = Just bounds}
  histogram <- instrument histograms name (\m -> meterCreateHistogram m name (Just "s") Nothing buckets)
  histogramRecord histogram seconds (attributes labels)

-- The WAI middleware's own metric has no route, which only the handlers know: they put it on the
-- request's span, where it is read back once the response is ready.
httpMetrics :: Middleware
httpMetrics app request respond = do
  started <- getMonotonicTime
  app request $ \response -> do
    finished <- getMonotonicTime
    context <- getContext
    route <- case lookupSpan context of
      Just requestSpan -> (\attrs -> lookupAttribute attrs "http.route" >>= fromAttribute) <$> Trace.spanGetAttributes requestSpan
      Nothing -> pure Nothing
    let fallback = if "/api/" `BS.isPrefixOf` rawPathInfo request then "unmatched" else "client"
    recordSeconds
      Quick
      "citadel.http.duration"
      (finished - started)
      [ ("route", fromMaybe fallback route),
        ("method", decodeUtf8Lenient (requestMethod request)),
        ("status", Text.pack (show (statusCode (responseStatus response))))
      ]
    respond response

gauge :: Text -> IO [([(Text, Text)], Double)] -> IO ()
gauge name current = do
  m <- meter
  void
    $ meterCreateObservableGaugeDouble m name Nothing Nothing defaultAdvisoryParameters
    $ [ \result ->
          tryAny current >>= \case
            Right values -> forM_ values (\(labels, value) -> observe result value (attributes labels))
            Left problem -> logError ("Reading " <> name <> " failed: " <> Text.pack (show problem))
      ]
