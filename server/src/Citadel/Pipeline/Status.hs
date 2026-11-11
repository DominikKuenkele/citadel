module Citadel.Pipeline.Status (currentStats, keepStatsFresh) where

import Citadel.App (App, Cache (..), Env (..), runApp)
import Citadel.Db (runDb)
import Citadel.Db.Papers (Stats)
import Citadel.Db.Papers qualified as Papers
import Citadel.Sources.Embedder qualified as Embedder
import Citadel.Telemetry (traced)
import Control.Concurrent (threadDelay)
import Control.Concurrent.MVar (modifyMVar, modifyMVar_)
import Control.Monad (forever)
import Control.Monad.Reader (ask, asks, liftIO)
import Data.Text (Text)
import Data.Time (diffUTCTime, getCurrentTime)
import UnliftIO.Exception (tryAny)

-- Counting every paper's progress reads the whole table, so the counts are kept for a
-- minute rather than taken for each view of the Status page.
currentStats :: App (Maybe Text, Stats)
currentStats = do
  env <- ask
  now <- liftIO getCurrentTime
  liftIO . modifyMVar env.envCache.stats $ \case
    Just (at, held) | diffUTCTime now at < 60 -> pure (Just (at, held), held)
    _ -> (\fresh -> (Just (now, fresh), fresh)) <$> runApp env counted

-- Counted anew outside the lock before the kept counts expire, so the page rarely waits.
keepStatsFresh :: App ()
keepStatsFresh = forever $ do
  env <- ask
  now <- liftIO getCurrentTime
  tryAny counted >>= either (const (pure ())) (\fresh -> liftIO (modifyMVar_ env.envCache.stats (const (pure (Just (now, fresh))))))
  liftIO (threadDelay (50 * 1000000))

counted :: App (Maybe Text, Stats)
counted = traced "count_stats" $ do
  -- Without the embedder, the page still shows, counting vectors of any model.
  model <- asks envEmbedder >>= fmap (either (const Nothing) Just) . tryAny . liftIO . Embedder.currentModel
  (model,) <$> runDb (Papers.stats model)
