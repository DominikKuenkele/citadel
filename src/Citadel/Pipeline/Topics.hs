module Citadel.Pipeline.Topics (addSeed, seedPaper) where

import Citadel.App (App, Env (..), runApp)
import Citadel.Db (runDb)
import Citadel.Db.Papers qualified as Papers
import Citadel.Db.Topics qualified as Topics
import Citadel.Domain.Paper (PaperRef (..))
import Citadel.Domain.Topic (Polarity (..), Topic (..))
import Citadel.Domain.User (UserId)
import Citadel.Pipeline.Ingest (enrichBatch)
import Citadel.Sources.Arxiv qualified as Arxiv
import Citadel.Telemetry (logError, traced)
import Control.Concurrent (forkIO)
import Control.Monad (void)
import Control.Monad.Reader (ask, asks, liftIO)
import Data.Foldable (for_)
import Data.Int (Int64)
import Data.Maybe (isJust, maybeToList)
import Data.Text qualified as Text
import UnliftIO.Exception (displayException, tryAny)

-- Unknown arXiv papers are imported; Anthology papers are all imported already.
addSeed :: UserId -> Int64 -> PaperRef -> App Bool
addSeed user topicId ref = traced "add_seed" $ do
  existing <- runDb (Papers.findPaper ref)
  paperId <- maybe (importPaper ref) (pure . Just) existing
  for_ paperId $ \p -> seedPaper user topicId p Positive
  pure (isJust paperId)
  where
    importPaper = \case
      ByAcl _ -> pure Nothing
      ByArxiv arxivId -> do
        arxiv <- asks envArxiv
        paper <- liftIO (Arxiv.fetchPaper arxiv arxivId)
        _ <- runDb (Papers.insertPapers (maybeToList paper))
        runDb (Papers.findPaper ref)

-- Nothing when the topic isn't the user's, since topic ids come from URLs.
seedPaper :: UserId -> Int64 -> Int64 -> Polarity -> App (Maybe Topic)
seedPaper user topicId paperId polarity = traced "seed_paper" $ do
  topics <- runDb (Topics.listTopics user)
  case [t | t <- topics, t.topicId == topicId] of
    [] -> pure Nothing
    topic : _ -> do
      runDb (Topics.setSeed user topicId paperId polarity)
      inBackground (enrichSeed paperId)
      pure (Just topic)

-- The lookup waits for Semantic Scholar's rate limit, which the hourly run can hold for
-- a while, so it runs after the response instead of delaying it.
inBackground :: App () -> App ()
inBackground action = do
  env <- ask
  liftIO (void (forkIO (runApp env action)))

-- A seed is looked up on Semantic Scholar right away, so the topic can rank with it
-- without waiting for the next hourly run. That run also retries it, so a failed
-- lookup doesn't fail the seeding.
enrichSeed :: Int64 -> App ()
enrichSeed paperId = traced "enrich_seed" $ do
  ref <- runDb (Papers.unenrichedRef paperId)
  for_ ref $ \r ->
    tryAny (enrichBatch [(paperId, r)]) >>= \case
      Left err -> logError ("Enriching seed " <> r <> " failed: " <> Text.pack (displayException err))
      Right _ -> pure ()
