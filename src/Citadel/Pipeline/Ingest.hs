module Citadel.Pipeline.Ingest (ingest, ingestHourly, enrichPending) where

import Citadel.App (App, Env (..))
import Citadel.Db (runDb)
import Citadel.Db.Papers qualified as Papers
import Citadel.Domain.ArxivId (parseArxivId)
import Citadel.Domain.Paper (ArxivPaper (..))
import Citadel.Sources.Arxiv (Announcement (..))
import Citadel.Sources.Arxiv qualified as Arxiv
import Citadel.Sources.SemanticScholar qualified as SemanticScholar
import Citadel.Telemetry (logError, logInfo, traced)
import Control.Concurrent (threadDelay)
import Control.Monad (forever)
import Control.Monad.Reader (asks, liftIO)
import Data.Foldable (for_, toList, traverse_)
import Data.Map.Strict qualified as Map
import Data.Maybe (mapMaybe)
import Data.Text qualified as Text
import UnliftIO.Exception (displayException, tryAny)

-- arXiv announces once per weekday. Polling hourly picks that up without tracking
-- its schedule, and runs without anything new are cheap.
ingestHourly :: App ()
ingestHourly = forever $ do
  result <- tryAny ingest
  for_ (either Just (const Nothing) result) $ \err ->
    logError ("Ingest failed: " <> Text.pack (displayException err))
  liftIO (threadDelay (60 * 60 * 1000000))

ingest :: App ()
ingest = traced "ingest" $ do
  importAnnouncements
  enrichPending

importAnnouncements :: App ()
importAnnouncements = traced "import_announcements" $ do
  http <- asks envHttp
  announcements <- liftIO (Arxiv.fetchAnnouncements http)
  let announcedOn = Map.fromList [(a.arxivId, a.announcedOn) | a <- announcements]
  missing <- mapMaybe parseArxivId . toList <$> runDb (Papers.missingArxivIds (Map.keys announcedOn))
  papers <- liftIO (Arxiv.fetchPapers http missing)
  runDb $ for_ papers $ \paper ->
    for_ (Map.lookup paper.arxivId announcedOn) $ \day -> Papers.insertPaper (Just day) paper
  logInfo ("Imported " <> showText (length papers) <> " of " <> showText (length announcements) <> " announced papers")

-- Papers S2 doesn't know yet stay unenriched and are retried on the next run.
enrichPending :: App ()
enrichPending = traced "enrich_pending" $ do
  semanticScholar <- asks envSemanticScholar
  pending <- mapMaybe parseArxivId . toList <$> runDb (Papers.unenrichedArxivIds (fromIntegral SemanticScholar.batchLimit))
  results <- liftIO (SemanticScholar.fetchEnrichments semanticScholar pending)
  let found = [(arxivId, enrichment) | (arxivId, Just enrichment) <- zip pending results]
  runDb (traverse_ (uncurry Papers.saveEnrichment) found)
  logInfo ("Enriched " <> showText (length found) <> " of " <> showText (length pending) <> " pending papers")

showText :: Int -> Text.Text
showText = Text.pack . show
