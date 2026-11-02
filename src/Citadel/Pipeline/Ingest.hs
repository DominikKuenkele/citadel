module Citadel.Pipeline.Ingest (runWorkers, runStepsOnce, backfill, embedBatch, enrichBatch) where

import Citadel.App (App, Env (..))
import Citadel.Db (runDb)
import Citadel.Db.Papers qualified as Papers
import Citadel.Db.Runs qualified as Runs
import Citadel.Db.SourceStates qualified as SourceStates
import Citadel.Domain.Paper (AnthologyPaper, PaperIds, semanticScholarRef)
import Citadel.Pipeline.Venues (harvestVenues)
import Citadel.Sources.Anthology (Snapshot (..))
import Citadel.Sources.Anthology qualified as Anthology
import Citadel.Sources.Arxiv (Page (..))
import Citadel.Sources.Arxiv qualified as Arxiv
import Citadel.Sources.Embedder (Embedded (..))
import Citadel.Sources.Embedder qualified as Embedder
import Citadel.Sources.SemanticScholar qualified as SemanticScholar
import Citadel.Telemetry (logError, logInfo, traced)
import Control.Concurrent (threadDelay)
import Control.Monad (forever, unless, when)
import Control.Monad.Reader (asks, liftIO)
import Data.Foldable (for_)
import Data.IORef (atomicModifyIORef', newIORef, readIORef)
import Data.Int (Int32, Int64)
import Data.Maybe (catMaybes, isJust)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (decodeUtf8, encodeUtf8)
import Data.Time (Day, addDays, getCurrentTime, utctDay)
import Data.Time.Format.ISO8601 (iso8601Show)
import GHC.Clock (getMonotonicTime)
import Hasql.Session (Session)
import UnliftIO.Async (mapConcurrently_)
import UnliftIO.Exception (displayException, tryAny)

-- Every step finds its own work in the database, so each runs in its own loop and none
-- waits for another; one that keeps failing, like a source that is down, holds up nothing.
runWorkers :: App ()
runWorkers = mapConcurrently_ (\(name, pause, step) -> forever (runStep name step >> liftIO (threadDelay (pause * 1000000)))) steps

-- For the tests: every step once, in the order a paper goes through them.
runStepsOnce :: App ()
runStepsOnce = for_ steps (\(name, _, step) -> runStep name step)

-- Names, and seconds to wait after each pass. Workers that ask a source what changed run
-- hourly, since the sources change at most daily; workers that process what the database
-- marks as due run continuously, as an idle pass costs only a count.
steps :: [(Text, Int, App ())]
steps =
  [ ("arxiv", hour, harvestRecent),
    ("anthology", hour, syncAnthology),
    ("venues", hour, harvestVenues),
    ("embeddings", minute, embedPending),
    ("enrichment", minute, enrichPending),
    ("citations", minute, refreshCitations)
  ]
  where
    minute = 60
    hour = 60 * minute

-- Recording the outcome is guarded too: a failure while the database is down must not end
-- the worker's loop.
runStep :: Text -> App () -> App ()
runStep name step = do
  failure <- either (Just . Text.pack . displayException) (const Nothing) <$> tryAny step
  for_ failure $ \message -> logError ("Step " <> name <> " failed: " <> message)
  tryAny (runDb (Runs.record name failure)) >>= either (\err -> logError ("Recording step " <> name <> " failed: " <> Text.pack (displayException err))) pure

-- The last three days cover weekends and short outages without keeping any state; longer
-- gaps are closed by running the backfill.
harvestRecent :: App ()
harvestRecent = do
  today <- utctDay <$> liftIO getCurrentTime
  harvest (Just (addDays (-3) today))

-- Only imports from arXiv: the running server's workers embed and enrich the new papers,
-- which keeps it the only client of the Semantic Scholar key and its rate limit.
backfill :: Maybe Day -> App ()
backfill modifiedSince = traced "backfill" $ do
  harvest modifiedSince
  logInfo "Backfill done; the server's workers embed and enrich the new papers."

data HarvestProgress = HarvestProgress
  { pages :: Int,
    records :: Int,
    inserted :: Int64,
    unreadable :: Int
  }

harvest :: Maybe Day -> App ()
harvest modifiedSince = traced "harvest" $ do
  arxiv <- asks envArxiv
  limit <- asks envImportLimit
  started <- liftIO getMonotonicTime
  progress <- liftIO (newIORef (HarvestProgress 0 0 0 0))
  Arxiv.harvest arxiv modifiedSince $ \page -> do
    sofar <- liftIO (readIORef progress)
    let papers = maybe id (\n -> take (n - sofar.records)) limit page.papers
    inserted <- runDb (Papers.insertPapers papers)
    p <- liftIO . atomicModifyIORef' progress $ \p ->
      let next = HarvestProgress (p.pages + 1) (p.records + length papers) (p.inserted + inserted) (p.unreadable + page.unreadable)
       in (next, next)
    elapsed <- liftIO (subtract started <$> getMonotonicTime)
    logInfo $
      "Harvest page "
        <> number p.pages
        <> ": "
        <> number p.records
        <> " records so far ("
        <> number p.inserted
        <> " new, "
        <> number p.unreadable
        <> " unreadable), changes up to "
        <> maybe "?" (Text.pack . iso8601Show) page.changedUpTo
        <> ", "
        <> duration elapsed
        <> " elapsed"
    pure (maybe True (p.records <) limit)

-- The dump always holds the whole Anthology, so the first import is also its backfill;
-- afterwards a daily conditional request only downloads it when it changed.
syncAnthology :: App ()
syncAnthology = traced "sync_anthology" $ do
  previous <- runDb (SourceStates.lastCheck "anthology")
  unless (maybe False snd previous) $ do
    anthology <- asks envAnthology
    let lastEtag = encodeUtf8 <$> (previous >>= fst)
    etag <-
      liftIO (Anthology.fetchIfChanged anthology lastEtag) >>= \case
        Nothing -> logInfo "Anthology unchanged since the last check" >> pure lastEtag
        Just snapshot -> importAnthology snapshot.papers >> pure snapshot.etag
    runDb (SourceStates.saveCheck "anthology" (decodeUtf8 <$> etag))

-- The dump lists the newest volumes first, so a limited import keeps the newest papers.
importAnthology :: [Maybe AnthologyPaper] -> App ()
importAnthology everything = do
  limit <- asks envImportLimit
  let entries = maybe everything (\n -> take n (filter isJust everything)) limit
  started <- liftIO getMonotonicTime
  let go [] _ _ _ = pure ()
      go remaining seen inserted unreadable = do
        let (chunk, rest) = splitAt 1000 remaining
            papers = catMaybes chunk
        new <- runDb (Papers.insertAnthologyPapers papers)
        let seen' = seen + length papers
            inserted' = inserted + new
            unreadable' = unreadable + (length chunk - length papers)
        elapsed <- liftIO (subtract started <$> getMonotonicTime)
        logInfo $
          "Anthology import: "
            <> number seen'
            <> " papers read ("
            <> number inserted'
            <> " new, "
            <> number unreadable'
            <> " unreadable), "
            <> duration elapsed
            <> " elapsed"
        go rest seen' inserted' unreadable'
  go entries (0 :: Int) (0 :: Int64) (0 :: Int)

-- Newest first and in small batches, so a paper imported while a long backlog is being
-- embedded is picked up within a batch or two.
embedPending :: App ()
embedPending = traced "embed_pending" $ do
  model <- asks envEmbedder >>= liftIO . Embedder.currentModel
  total <- runDb (Papers.countUnembedded model)
  started <- liftIO getMonotonicTime
  let go done = do
        batch <- runDb (Papers.unembedded model 16)
        unless (null batch) $ do
          embedBatch batch
          let done' = done + length batch
          elapsed <- liftIO (subtract started <$> getMonotonicTime)
          when (done' `mod` 320 == 0 || length batch < 16) $
            logInfo ("Embedding: " <> number done' <> " of " <> number total <> " papers without one, " <> duration elapsed <> " elapsed")
          go done'
  unless (total == 0) (go (0 :: Int))

embedBatch :: [(Int64, Text, Text)] -> App ()
embedBatch papers = do
  embedder <- asks envEmbedder
  embedded <- liftIO (Embedder.embed embedder [(title, abstract) | (_, title, abstract) <- papers])
  runDb (Papers.saveEmbeddings embedded.model (zip [paperId | (paperId, _, _) <- papers] embedded.vectors))

-- Papers S2 doesn't know yet stay pending and are asked about again a day later.
enrichPending :: App ()
enrichPending =
  traced "enrich_pending" $
    inBatches "Enrichment" Papers.countDueForLookup Papers.dueForLookup enrichBatch

-- Returns how many of the papers Semantic Scholar knew.
enrichBatch :: [(Int64, Text)] -> App Int
enrichBatch papers = do
  semanticScholar <- asks envSemanticScholar
  results <- liftIO (SemanticScholar.fetchEnrichments semanticScholar (map snd papers))
  runDb (Papers.markLookedUp (map fst papers))
  let found = [(paperId, enrichment) | (paperId, Just enrichment) <- zip (map fst papers) results]
  runDb (Papers.saveEnrichments found)
  merged <- runDb Papers.mergeDuplicates
  unless (merged == 0) $ logInfo ("Merged " <> number merged <> " papers into their arXiv versions")
  pure (length found)

-- Older papers are included because their citations can still rise; each paper is due
-- once a day, which at full size is a few hundred batch requests per day.
refreshCitations :: App ()
refreshCitations = traced "refresh_citations" $
  inBatches "Citation refresh" Papers.countDueForRefresh Papers.dueForRefresh $ \papers -> do
    semanticScholar <- asks envSemanticScholar
    results <- liftIO (SemanticScholar.fetchCitations semanticScholar (map snd papers))
    runDb (Papers.saveCitations (zip (map fst papers) results))
    pure (length (catMaybes results))

-- Pages through papers by id, so ones that stay pending can't block those after them.
-- The total is counted up front to report progress and the time left.
inBatches :: Text -> Session Int64 -> (Int64 -> Int32 -> Session [(Int64, PaperIds)]) -> ([(Int64, Text)] -> App Int) -> App ()
inBatches label countDue page process = do
  total <- runDb countDue
  started <- liftIO getMonotonicTime
  let go after done found = do
        batch <- runDb (page after (fromIntegral SemanticScholar.batchLimit))
        unless (null batch) $ do
          hits <- process [(paperId, ref) | (paperId, ids) <- batch, Just ref <- [semanticScholarRef ids]]
          let done' = done + length batch
              found' = found + hits
          elapsed <- liftIO (subtract started <$> getMonotonicTime)
          let remaining = elapsed / fromIntegral done' * fromIntegral (max 0 (fromIntegral total - done'))
          logInfo $
            label
              <> ": "
              <> number done'
              <> " / "
              <> number total
              <> " papers ("
              <> percent done' total
              <> "), "
              <> number found'
              <> " found, "
              <> duration elapsed
              <> " elapsed, ~"
              <> duration remaining
              <> " left"
          go (maximum (map fst batch)) done' found'
  unless (total == 0) $ go 0 (0 :: Int) (0 :: Int)

number :: (Integral a, Show a) => a -> Text
number n = sign <> Text.intercalate "," (reverse (map Text.reverse (Text.chunksOf 3 (Text.reverse digits))))
  where
    (sign, digits) = if n < 0 then ("-", Text.pack (show (negate n))) else ("", Text.pack (show n))

percent :: Int -> Int64 -> Text
percent done total
  | total <= 0 = "100%"
  | otherwise = Text.pack (show (min 100 (done * 100 `div` fromIntegral total))) <> "%"

duration :: Double -> Text
duration seconds
  | total < 60 = Text.pack (show total) <> "s"
  | total < 3600 = Text.pack (show (total `div` 60)) <> "m" <> pad (total `mod` 60) <> "s"
  | otherwise = Text.pack (show (total `div` 3600)) <> "h" <> pad (total `mod` 3600 `div` 60) <> "m"
  where
    total = round seconds :: Int
    pad n = (if n < 10 then "0" else "") <> Text.pack (show n)
