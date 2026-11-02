module Citadel.Pipeline.Topics (addSeed, enrichSeed) where

import Citadel.App (App, Env (..))
import Citadel.Db (runDb)
import Citadel.Db.Papers qualified as Papers
import Citadel.Db.Topics qualified as Topics
import Citadel.Domain.Paper (PaperRef (..))
import Citadel.Domain.Topic (Polarity (..))
import Citadel.Domain.User (UserId)
import Citadel.Pipeline.Ingest (enrichBatch)
import Citadel.Sources.Arxiv qualified as Arxiv
import Citadel.Telemetry (logError, traced)
import Control.Monad.Reader (asks, liftIO)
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
  for_ paperId $ \p -> do
    runDb (Topics.upsertSeed user topicId p Positive)
    enrichSeed p
  pure (isJust paperId)
  where
    importPaper = \case
      ByAcl _ -> pure Nothing
      ByArxiv arxivId -> do
        arxiv <- asks envArxiv
        paper <- liftIO (Arxiv.fetchPaper arxiv arxivId)
        _ <- runDb (Papers.insertPapers (maybeToList paper))
        runDb (Papers.findPaper ref)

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
