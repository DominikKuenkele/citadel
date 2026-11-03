module Citadel.Pipeline.Topics (addSeed, seedPaper) where

import Citadel.App (App, Env (..), runApp)
import Citadel.Db (runDb)
import Citadel.Db.Papers qualified as Papers
import Citadel.Db.Topics qualified as Topics
import Citadel.Domain.Paper (PaperRef (..))
import Citadel.Domain.Topic (Polarity (..), Topic (..))
import Citadel.Domain.User (UserId)
import Citadel.Pipeline.Ingest (embedBatch, enrichBatch)
import Citadel.Sources.Arxiv qualified as Arxiv
import Citadel.Sources.Embedder qualified as Embedder
import Citadel.Telemetry (logError, traced)
import Control.Concurrent (forkIO)
import Control.Monad (void)
import Control.Monad.Reader (ask, asks, liftIO)
import Data.Foldable (for_, traverse_)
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
      inBackground (prepareSeed paperId)
      pure (Just topic)

-- The lookup waits for Semantic Scholar's rate limit, which the background lookups can
-- hold for a while, so it runs after the response instead of delaying it.
inBackground :: App () -> App ()
inBackground action = do
  env <- ask
  liftIO (void (forkIO (runApp env action)))

-- A seed is embedded and looked up on Semantic Scholar right away, so the topic can rank
-- with it without waiting for the background workers. They also retry both, so a
-- failure doesn't fail the seeding.
prepareSeed :: Int64 -> App ()
prepareSeed paperId = traced "prepare_seed" $ do
  attempt "Embedding" $ do
    model <- asks envEmbedder >>= liftIO . Embedder.currentModel
    runDb (Papers.unembeddedPaper model paperId) >>= traverse_ (embedBatch . pure)
  unenriched <- runDb (Papers.unenrichedPaper paperId)
  for_ unenriched $ \paper -> attempt "Enriching" (void (enrichBatch [paper]))
  where
    attempt what action =
      tryAny action >>= either (\err -> logError (what <> " seed " <> Text.pack (show paperId) <> " failed: " <> Text.pack (displayException err))) pure
