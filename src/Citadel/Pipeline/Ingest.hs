module Citadel.Pipeline.Ingest (ingestHourly, backfill, enrichPending) where

import Citadel.App (App, Env (..))
import Citadel.Db (runDb)
import Citadel.Db.Papers qualified as Papers
import Citadel.Sources.Arxiv (Page (..))
import Citadel.Sources.Arxiv qualified as Arxiv
import Citadel.Sources.SemanticScholar qualified as SemanticScholar
import Citadel.Telemetry (logError, logInfo, traced)
import Control.Concurrent (threadDelay)
import Control.Monad (forever, unless)
import Control.Monad.Reader (asks, liftIO)
import Data.Foldable (for_)
import Data.Int (Int64)
import Data.Text qualified as Text
import Data.Time (Day, addDays, getCurrentTime, utctDay)
import UnliftIO.Exception (displayException, tryAny)

-- Harvesting the changes of the last few days each hour covers weekends and short
-- outages without keeping any state; longer gaps are closed by running the backfill.
ingestHourly :: App ()
ingestHourly = forever $ do
  result <- tryAny $ traced "ingest" $ do
    today <- utctDay <$> liftIO getCurrentTime
    harvest (Just (addDays (-3) today))
    enrichPending
  for_ (either Just (const Nothing) result) $ \err ->
    logError ("Ingest failed: " <> Text.pack (displayException err))
  liftIO (threadDelay (60 * 60 * 1000000))

backfill :: Maybe Day -> App ()
backfill modifiedSince = traced "backfill" $ do
  harvest modifiedSince
  enrichPending

harvest :: Maybe Day -> App ()
harvest modifiedSince = traced "harvest" $ do
  http <- asks envHttp
  Arxiv.harvest http modifiedSince $ \page -> do
    inserted <- runDb (Papers.insertPapers page.papers)
    logInfo $
      "Harvested "
        <> showText (length page.papers)
        <> " records: "
        <> showText inserted
        <> " new, "
        <> showText page.unreadable
        <> " unreadable"

-- Papers S2 doesn't know yet stay pending and are retried on the next run.
enrichPending :: App ()
enrichPending = traced "enrich_pending" (go 0)
  where
    go :: Int64 -> App ()
    go after = do
      semanticScholar <- asks envSemanticScholar
      pending <- runDb (Papers.unenrichedAfter after (fromIntegral SemanticScholar.batchLimit))
      unless (null pending) $ do
        let ids = map snd pending
        results <- liftIO (SemanticScholar.fetchEnrichments semanticScholar ids)
        let found = [(arxivId, enrichment) | (arxivId, Just enrichment) <- zip ids results]
        runDb (Papers.saveEnrichments found)
        logInfo ("Enriched " <> showText (length found) <> " of " <> showText (length ids) <> " pending papers")
        go (maximum (map fst pending))

showText :: (Show a) => a -> Text.Text
showText = Text.pack . show
