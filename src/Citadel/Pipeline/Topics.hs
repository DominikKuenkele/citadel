module Citadel.Pipeline.Topics (addSeed) where

import Citadel.App (App, Env (..))
import Citadel.Db (runDb)
import Citadel.Db.Papers qualified as Papers
import Citadel.Db.Topics qualified as Topics
import Citadel.Domain.ArxivId (ArxivId)
import Citadel.Domain.Topic (Polarity (..))
import Citadel.Domain.User (UserId)
import Citadel.Pipeline.Ingest (enrichPending)
import Citadel.Sources.Arxiv qualified as Arxiv
import Citadel.Telemetry (traced)
import Control.Monad.Reader (asks, liftIO)
import Data.Foldable (for_)
import Data.Int (Int64)
import Data.Maybe (isJust, maybeToList)

-- Unknown papers are imported and enriched right away, so the topic can rank
-- with the new seed without waiting for the next hourly run.
addSeed :: UserId -> Int64 -> ArxivId -> App Bool
addSeed user topicId arxivId = traced "add_seed" $ do
  existing <- runDb (Papers.paperIdByArxivId arxivId)
  paperId <- maybe importPaper (pure . Just) existing
  for_ paperId $ \p -> runDb (Topics.upsertSeed user topicId p Positive)
  pure (isJust paperId)
  where
    importPaper = do
      http <- asks envHttp
      paper <- liftIO (Arxiv.fetchPaper http arxivId)
      _ <- runDb (Papers.insertPapers (maybeToList paper))
      enrichPending
      runDb (Papers.paperIdByArxivId arxivId)
