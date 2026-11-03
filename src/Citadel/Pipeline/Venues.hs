module Citadel.Pipeline.Venues (harvestVenues, includeVenue, addVenue) where

import Citadel.App (App, Env (..))
import Citadel.Db (runDb)
import Citadel.Db.Papers qualified as Papers
import Citadel.Db.Venues qualified as Venues
import Citadel.Domain.Paper (VenuePaper (..))
import Citadel.Sources.SemanticScholar (VenuePage (..))
import Citadel.Sources.SemanticScholar qualified as SemanticScholar
import Citadel.Telemetry (logInfo, traced)
import Control.Monad.Reader (asks, liftIO)
import Data.Foldable (for_)
import Data.List (sortOn)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, listToMaybe)
import Data.Ord (Down (..))
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (getCurrentTime, toGregorian, utctDay)

-- A venue is imported over all its years once, then each day only from last year on,
-- which catches proceedings that appear late.
harvestVenues :: App ()
harvestVenues = traced "harvest_venues" $ do
  venues <- runDb Venues.due
  (thisYear, _, _) <- toGregorian . utctDay <$> liftIO getCurrentTime
  for_ venues $ \(name, query, backfilled) -> do
    let sinceYear = if backfilled then Just (thisYear - 1) else Nothing
    client <- asks envSemanticScholar
    limit <- asks envImportLimit
    let go token seen inserted = do
          page <- liftIO (SemanticScholar.searchVenue client query sinceYear token)
          let papers = maybe id (\n -> take (n - seen)) limit (catMaybes page.papers)
          new <- runDb (Papers.insertVenuePapers papers)
          runDb (Papers.refreshDerived new)
          let seen' = seen + length papers
              inserted' = inserted + length new
          logInfo $
            "Venue "
              <> name
              <> ": "
              <> showText seen'
              <> " / "
              <> showText page.total
              <> " papers ("
              <> showText inserted'
              <> " new)"
          for_ (if maybe True (seen' <) limit then page.token else Nothing) $ \t -> go (Just t) seen' inserted'
    go Nothing (0 :: Int) 0
    runDb (Venues.markHarvested name)

-- The venue filter splits on commas, so a name containing one is searched by the first
-- comma-free alternate name that actually finds papers.
includeVenue :: Text -> App (Either Text ())
includeVenue name = traced "include_venue" $ includeBy name

includeBy :: Text -> App (Either Text ())
includeBy name
  | not (Text.elem ',' name) = Right <$> runDb (Venues.include name name)
  | otherwise = do
      client <- asks envSemanticScholar
      sample <- runDb (Venues.samplePaper name)
      alternates <- maybe (pure []) (liftIO . SemanticScholar.alternateVenueNames client . ("CorpusId:" <>) . showText) sample
      found <- firstSearchable client [a | a <- alternates, not (Text.elem ',' a)]
      case found of
        Just query -> Right <$> runDb (Venues.include name query)
        Nothing -> pure (Left ("Semantic Scholar has no comma-free name to search " <> name <> " by; try adding it by an abbreviation."))
  where
    firstSearchable client = \case
      [] -> pure Nothing
      candidate : rest -> do
        page <- liftIO (SemanticScholar.searchVenue client candidate Nothing Nothing)
        if page.total > 0 then pure (Just candidate) else firstSearchable client rest

-- A venue typed in by hand is kept under the name Semantic Scholar uses for its papers.
addVenue :: Text -> App (Either Text Text)
addVenue typed = traced "add_venue" $ do
  client <- asks envSemanticScholar
  page <- liftIO (SemanticScholar.searchVenue client query Nothing Nothing)
  case mostCommonVenue page of
    Nothing -> pure (Left ("Semantic Scholar has no papers for \"" <> query <> "\"."))
    Just name -> do
      runDb (Venues.include name query)
      pure (Right ("Added " <> name <> " (" <> showText page.total <> " papers in Semantic Scholar)."))
  where
    query = Text.strip typed
    mostCommonVenue page =
      fst <$> listToMaybe (sortOn (Down . snd) (Map.toList (Map.fromListWith (+) [(p.venue, 1 :: Int) | Just p <- page.papers])))

showText :: (Show a) => a -> Text
showText = Text.pack . show
