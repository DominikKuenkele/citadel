module Citadel.Pipeline.Status (currentStats, keepStatsFresh) where

import Citadel.App (App, Cache (..), Env (..), runApp)
import Citadel.Db (runDb)
import Citadel.Db.Papers (Stats)
import Citadel.Db.Papers qualified as Papers
import Citadel.Sources.Embedder qualified as Embedder
import Citadel.Telemetry (logError, traced)
import Control.Concurrent (threadDelay)
import Control.Concurrent.MVar (modifyMVar, modifyMVar_)
import Control.Exception (displayException)
import Control.Monad (forever, when)
import Control.Monad.Reader (ask, asks, liftIO)
import Data.IORef (readIORef, writeIORef)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (diffUTCTime, getCurrentTime)
import UnliftIO.Exception (tryAny)

-- Counting every paper's progress reads the whole table, so the counts are kept for a
-- minute rather than taken for each view of the Status page.
currentStats :: App (Maybe Text, Stats)
currentStats = do
  env <- ask
  now <- liftIO getCurrentTime
  liftIO (writeIORef env.envCache.statsViewed (Just now))
  liftIO . modifyMVar env.envCache.stats $ \case
    Just (at, held) | diffUTCTime now at < 60 -> pure (Just (at, held), held)
    _ -> (\fresh -> (Just (now, fresh), fresh)) <$> runApp env counted

-- Counted anew outside the lock before the kept counts expire, so the page rarely waits,
-- but only while someone looks at it.
keepStatsFresh :: App ()
keepStatsFresh = forever $ do
  env <- ask
  now <- liftIO getCurrentTime
  viewed <- liftIO (readIORef env.envCache.statsViewed)
  when (any (\at -> diffUTCTime now at < 300) viewed) $
    tryAny counted >>= \case
      Left problem -> logError ("Counting the status failed: " <> Text.pack (displayException problem))
      Right fresh -> liftIO (modifyMVar_ env.envCache.stats (const (pure (Just (now, fresh)))))
  liftIO (threadDelay (50 * 1000000))

counted :: App (Maybe Text, Stats)
counted = traced "count_stats" $ do
  -- Without the embedder, the page still shows, counting vectors of any model.
  model <- asks envEmbedder >>= fmap (either (const Nothing) Just) . tryAny . liftIO . Embedder.currentModel
  (model,) <$> runDb (Papers.stats model)
