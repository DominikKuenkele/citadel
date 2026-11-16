module Citadel.Pipeline.Ingest (Step (..), steps, watchWork, runWorkers, runStepsOnce, backfill, rederive, embedBatch, enrichBatch, mergeDuplicates, findOrImport) where

import Citadel.App (App, Env (..), runApp)
import Citadel.Db (inTransaction, runDb)
import Citadel.Db.AppTokens qualified as AppTokens
import Citadel.Db.Papers (OpenAlexRow (..), Progress (..), Stats (..))
import Citadel.Db.Papers qualified as Papers
import Citadel.Db.Runs qualified as Runs
import Citadel.Db.SourceStates qualified as SourceStates
import Citadel.Db.TopicFits qualified as TopicFits
import Citadel.Domain.CitationRefresh (batchDue)
import Citadel.Domain.Paper (AnthologyPaper, PaperIds, PaperRef (..), semanticScholarRef)
import Citadel.Pipeline.Pdfs (cleanUpFiles, extractTexts, renderAnnotations)
import Citadel.Pipeline.Venues (harvestVenues, learnVenueAliases)
import Citadel.Sources.Anthology (Snapshot (..))
import Citadel.Sources.Anthology qualified as Anthology
import Citadel.Sources.Arxiv (Page (..))
import Citadel.Sources.Arxiv qualified as Arxiv
import Citadel.Sources.Embedder (Embedded (..))
import Citadel.Sources.Embedder qualified as Embedder
import Citadel.Sources.OpenAlex (Work (..))
import Citadel.Sources.OpenAlex qualified as OpenAlex
import Citadel.Sources.SemanticScholar qualified as SemanticScholar
import Citadel.Telemetry (Pace (..), count, gauge, logError, logInfo, recordSeconds, traced)
import Control.Concurrent (threadDelay)
import Control.Monad (forever, unless, when)
import Control.Monad.Reader (asks, liftIO)
import Data.Foldable (for_)
import Data.IORef (atomicModifyIORef', newIORef, readIORef)
import Data.Int (Int32, Int64)
import Data.List (nub)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, isJust, mapMaybe, maybeToList)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (decodeUtf8, encodeUtf8)
import Data.Time (Day, UTCTime, addDays, getCurrentTime, utctDay)
import Data.Time.Format.ISO8601 (iso8601Show)
import GHC.Clock
  ( getMonotonicTime,
  )
import Hasql.Session (Session)
import UnliftIO.Async (mapConcurrently_)
import UnliftIO.Exception (displayException, tryAny)

-- Every step finds its own work in the database, so each runs in its own loop and none
-- waits for another; one that keeps failing, like a source that is down, holds up nothing.
runWorkers :: App ()
runWorkers = do
  refresh <- asks envCitationRefresh
  mapConcurrently_
    (\Step {name, pause, work} -> forever (runStep name work >> liftIO (threadDelay (pause * 1000000))))
    [step | step <- steps, refresh || step.name /= citationRefresh.name]

-- For the tests: every step once, in the order a paper goes through them.
runStepsOnce :: App ()
runStepsOnce = for_ steps (\step -> runStep step.name step.work)

data Step = Step {name :: Text, label :: Text, rhythm :: Text, pause :: Int, work :: App ()}

-- Workers that ask a source what changed run hourly, since the sources change at most daily;
-- workers that process what the database marks as due run continuously, as an idle pass costs
-- only a count.
steps :: [Step]
steps =
  [ Step "arxiv" "arXiv harvest" "hourly, the last three days" hour harvestRecent,
    Step "anthology" "Anthology" "checked hourly, imported when the dump changed, at most daily" hour syncAnthology,
    Step "venues" "Venue harvest" "hourly, each venue once a day" hour harvestVenues,
    Step "venue-aliases" "Venue aliases" "daily, learned from papers placed by more than one source" day learnVenueAliases,
    Step "file-cleanup" "File cleanup" "daily, stored files no PDF refers to any more" day cleanUpFiles,
    Step "texts" "Text extraction" "continuously, the text of PDFs added to libraries" minute extractTexts,
    Step "annotations" "reMarkable annotations" "continuously, drawn onto the PDFs they were made on" minute renderAnnotations,
    Step "embeddings" "Embedding" "continuously, newest papers first" minute embedPending,
    Step "enrichment" "Semantic Scholar lookup" "continuously, unknown papers again a day later" minute enrichPending,
    Step "openalex" "OpenAlex lookup" "continuously, found papers again after a week, unknown ones after a day" minute openAlexPending,
    citationRefresh
  ]
  where
    hour = 60 * minute
    day = 24 * hour

citationRefresh :: Step
citationRefresh = Step "citations" "Citation refresh" "each paper about weekly, in batches of 500 spread evenly over the week" minute refreshCitations

minute :: Int
minute = 60

watchWork :: Env -> IO ()
watchWork env = do
  gauge "citadel.work.due" $ do
    model <- either (const Nothing) Just <$> tryAny (Embedder.currentModel env.envEmbedder)
    stats <- runApp env (runDb (Papers.stats model))
    pure
      [ ([("stage", "embeddings")], fromIntegral stats.embedding.due),
        ([("stage", "enrichment")], fromIntegral stats.semanticScholar.due),
        ([("stage", "openalex")], fromIntegral stats.openAlex.due),
        ([("stage", "citations")], fromIntegral stats.citations.due)
      ]
  gauge "citadel.papers" $ do
    stats <- runApp env (runDb (Papers.stats Nothing))
    pure
      [ ([("source", "arxiv")], fromIntegral stats.fromArxiv),
        ([("source", "anthology")], fromIntegral stats.fromAnthology),
        ([("source", "venues")], fromIntegral stats.fromVenuesOnly)
      ]
  gauge "citadel.device.last_seen" $
    map (\(device, seconds) -> ([("device", device)], seconds)) <$> runApp env (runDb AppTokens.lastSeen)

-- Recording the outcome is guarded too: a failure while the database is down must not end
-- the worker's loop.
runStep :: Text -> App () -> App ()
runStep name step = do
  started <- liftIO getMonotonicTime
  failure <- either (Just . Text.pack . displayException) (const Nothing) <$> tryAny step
  finished <- liftIO getMonotonicTime
  count "citadel.worker.runs" [("stage", name), ("outcome", maybe "ok" (const "failed") failure)]
  recordSeconds Slow "citadel.worker.duration" (finished - started) [("stage", name)]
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

rederive :: App ()
rederive = traced "rederive" (go 0 0)
  where
    go after done =
      runDb (Papers.paperIdsAfter after 1000) >>= \case
        [] -> logInfo ("Derived the values of " <> number done <> " papers again")
        ids -> do
          runDb (Papers.refreshDerived ids)
          go (last ids) (done + length ids)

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

findOrImport :: PaperRef -> App (Maybe Int64)
findOrImport ref =
  runDb (Papers.findPaper ref) >>= \case
    Just paperId -> pure (Just paperId)
    Nothing -> case ref of
      ByAcl _ -> pure Nothing
      ByArxiv arxivId -> do
        arxiv <- asks envArxiv
        paper <- liftIO (Arxiv.fetchPaper arxiv arxivId)
        _ <- runDb (Papers.insertPapers (maybeToList paper))
        runDb (Papers.findPaper ref)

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
        changed <- runDb (Papers.insertAnthologyPapers papers)
        runDb (Papers.refreshDerived (map fst changed))
        let seen' = seen + length papers
            inserted' = inserted + fromIntegral (length (filter snd changed))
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
  let ids = [paperId | (paperId, _, _) <- papers]
  runDb . inTransaction $ do
    Papers.saveEmbeddings embedded.model (zip ids embedded.vectors)
    TopicFits.fitPapers ids
    TopicFits.refitTopicsSeededBy ids

enrichPending :: App ()
enrichPending =
  traced "enrich_pending" $
    inBatches "Semantic Scholar lookup" Papers.countDueForLookup Papers.dueForLookup SemanticScholar.batchLimit $ \papers ->
      enrichBatch [(paperId, ids, doi) | (paperId, (ids, doi)) <- papers]

-- Asked about again by DOI, since S2 links far from every Anthology paper to its Anthology id.
enrichBatch :: [(Int64, PaperIds, Maybe Text)] -> App Int
enrichBatch papers = do
  semanticScholar <- asks envSemanticScholar
  let byId = [(paperId, ref) | (paperId, ids, _) <- papers, Just ref <- [semanticScholarRef ids]]
      lookUp refs = zip (map fst refs) <$> liftIO (SemanticScholar.fetchEnrichments semanticScholar (map snd refs))
  first <- lookUp byId
  let known = Set.fromList [paperId | (paperId, Just _) <- first]
  byDoi <- lookUp [(paperId, "DOI:" <> doi) | (paperId, _, Just doi) <- papers, not (Set.member paperId known)]
  runDb (Papers.markLookedUp [paperId | (paperId, _, _) <- papers])
  let found = [(paperId, enrichment) | (paperId, Just enrichment) <- first <> byDoi]
  runDb (Papers.saveEnrichments found)
  merged <- mergeDuplicates
  runDb (Papers.refreshDerived (nub (map fst found <> merged)))
  pure (length found)

mergeDuplicates :: App [Int64]
mergeDuplicates = do
  kept <- runDb (inTransaction (Papers.mergeDuplicates >>= \kept -> kept <$ TopicFits.refitTopicsSeededBy kept))
  unless (null kept) $ logInfo ("Merged " <> number (length kept) <> " papers into their arXiv versions")
  pure kept

openAlexPending :: App ()
openAlexPending =
  traced "openalex_pending" $
    inBatches "OpenAlex lookup" Papers.countDueForOpenAlex Papers.dueForOpenAlex OpenAlex.batchLimit $ \rows -> do
      client <- asks envOpenAlex
      let asked = [(row.paperId, request, keys) | (_, row) <- rows, Just (request, keys) <- [OpenAlex.refsFor row.ids row.doi]]
      works <- liftIO (OpenAlex.fetchWorks client [request | (_, request, _) <- asked])
      hIndexes <- Map.fromList <$> liftIO (OpenAlex.fetchHIndexes client [a | w <- works, Just a <- w.authorIds])
      let byRef = Map.fromList [(ref, w) | w <- works, ref <- w.refs]
          found = [(paperId, w) | (paperId, _, keys) <- asked, w : _ <- [mapMaybe (`Map.lookup` byRef) keys]]
          refsOf prefix = [(w.workId, value) | w <- works, ref <- w.refs, Just value <- [Text.stripPrefix prefix ref]]
      runDb (Papers.saveOpenAlex [(paperId, w.workId, w.citationCount, (w.venue, w.sourceId), map (>>= (`Map.lookup` hIndexes)) w.authorIds) | (paperId, w) <- found])
      runDb (Papers.markOpenAlexLookedUp (map fst rows))
      linked <- runDb (Papers.linkOpenAlex (refsOf "arxiv:") (refsOf "doi:") (refsOf "acl:"))
      merged <- mergeDuplicates
      runDb (Papers.refreshDerived (nub (map fst found <> linked <> merged)))
      pure (length found)

-- Older papers are included because their citations can still rise.
refreshCitations :: App ()
refreshCitations = do
  asOf <- liftIO getCurrentTime
  due <- runDb (Papers.dueForRefresh asOf (fromIntegral SemanticScholar.batchLimit))
  unless (null due) $ do
    (papers, lastBatch) <- runDb Papers.refreshState
    when (batchDue SemanticScholar.batchLimit asOf papers lastBatch [refreshed | (_, _, refreshed) <- due]) $
      traced "refresh_citations" $ do
        let asked = [(paperId, ref) | (paperId, ids, _) <- due, Just ref <- [semanticScholarRef ids]]
        semanticScholar <- asks envSemanticScholar
        results <- liftIO (SemanticScholar.fetchCitations semanticScholar (map snd asked))
        runDb (Papers.saveCitations (zip (map fst asked) results))
        runDb (Papers.refreshDerived (map fst asked))
        logInfo ("Citation refresh: " <> number (length (catMaybes results)) <> " of " <> number (length asked) <> " papers found")

-- By id, so papers that stay pending can't block those after them.
-- What is due as the run starts, so that papers falling due meanwhile wait for the next run
-- rather than lengthen this one past its count.
inBatches :: Text -> (UTCTime -> Session Int64) -> (UTCTime -> Int64 -> Int32 -> Session [(Int64, a)]) -> Int -> ([(Int64, a)] -> App Int) -> App ()
inBatches label countDue page size process = do
  asOf <- liftIO getCurrentTime
  total <- runDb (countDue asOf)
  started <- liftIO getMonotonicTime
  let go after done found = do
        batch <- runDb (page asOf after (fromIntegral size))
        unless (null batch) $ do
          hits <- process batch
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
