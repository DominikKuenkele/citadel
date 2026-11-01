module Citadel.Pipeline.Ingest (ingestHourly, backfill, enrichPending) where

import Citadel.App (App, Env (..))
import Citadel.Db (runDb)
import Citadel.Db.Papers qualified as Papers
import Citadel.Domain.ArxivId (ArxivId)
import Citadel.Sources.Arxiv (Page (..))
import Citadel.Sources.Arxiv qualified as Arxiv
import Citadel.Sources.SemanticScholar qualified as SemanticScholar
import Citadel.Telemetry (logError, logInfo, traced)
import Control.Concurrent (threadDelay)
import Control.Monad (forever, unless)
import Control.Monad.Reader (asks, liftIO)
import Data.Foldable (for_)
import Data.Int (Int32, Int64)
import Data.Text qualified as Text
import Data.Time (Day, addDays, getCurrentTime, utctDay)
import Hasql.Session (Session)
import UnliftIO.Exception (displayException, tryAny)

-- Harvesting the changes of the last few days each hour covers weekends and short
-- outages without keeping any state; longer gaps are closed by running the backfill.
ingestHourly :: App ()
ingestHourly = forever $ do
  result <- tryAny $ traced "ingest" $ do
    today <- utctDay <$> liftIO getCurrentTime
    harvest (Just (addDays (-3) today))
    enrichPending
    refreshCitations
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
enrichPending = traced "enrich_pending" $
  inBatches Papers.unenrichedAfter $ \ids -> do
    semanticScholar <- asks envSemanticScholar
    results <- liftIO (SemanticScholar.fetchEnrichments semanticScholar ids)
    let found = [(arxivId, enrichment) | (arxivId, Just enrichment) <- zip ids results]
    runDb (Papers.saveEnrichments found)
    logInfo ("Enriched " <> showText (length found) <> " of " <> showText (length ids) <> " pending papers")

-- Older papers are included because their citations can still rise; each paper is due
-- once a day, which at full size is a few hundred batch requests per day.
refreshCitations :: App ()
refreshCitations = traced "refresh_citations" $
  inBatches Papers.dueForRefresh $ \ids -> do
    semanticScholar <- asks envSemanticScholar
    results <- liftIO (SemanticScholar.fetchCitations semanticScholar ids)
    runDb (Papers.saveCitations (zip ids results))
    logInfo ("Refreshed citations of " <> showText (length ids) <> " papers")

-- Pages through papers by id, so ones that stay pending can't block those after them.
inBatches :: (Int64 -> Int32 -> Session [(Int64, ArxivId)]) -> ([ArxivId] -> App ()) -> App ()
inBatches page process = go 0
  where
    go after = do
      batch <- runDb (page after (fromIntegral SemanticScholar.batchLimit))
      unless (null batch) $ do
        process (map snd batch)
        go (maximum (map fst batch))

showText :: (Show a) => a -> Text.Text
showText = Text.pack . show
