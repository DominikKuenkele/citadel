module Citadel.Pipeline.Topics (addSeed, seedPaper, unseedPaper) where

import Citadel.App (App, Env (..), runApp)
import Citadel.Db (inTransaction, runDb)
import Citadel.Db.Papers qualified as Papers
import Citadel.Db.TopicFits qualified as TopicFits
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
import Data.Foldable (find, for_, traverse_)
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

-- Nothing when the topic isn't the user's, since topic ids come from URLs. The topic's
-- fits are redone with the change, so its list ranks by the new seed as soon as it's
-- answered; a seed without a vector yet joins them once it's embedded.
seedPaper :: UserId -> Int64 -> Int64 -> Polarity -> App (Maybe Topic)
seedPaper user topicId paperId polarity = traced "seed_paper" $ do
  topic <- ownTopic user topicId
  for_ topic $ \_ -> do
    runDb (inTransaction (Topics.setSeed user topicId paperId polarity >> TopicFits.refitTopics [topicId]))
    inBackground (prepareSeed paperId)
  pure topic

unseedPaper :: UserId -> Int64 -> Int64 -> App ()
unseedPaper user topicId paperId = traced "unseed_paper" $ do
  topic <- ownTopic user topicId
  for_ topic $ \_ -> runDb (inTransaction (Topics.deleteSeed user topicId paperId >> TopicFits.refitTopics [topicId]))

ownTopic :: UserId -> Int64 -> App (Maybe Topic)
ownTopic user topicId = find (\t -> t.topicId == topicId) <$> runDb (Topics.listTopics user)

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
