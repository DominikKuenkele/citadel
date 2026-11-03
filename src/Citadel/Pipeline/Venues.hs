module Citadel.Pipeline.Venues (harvestVenues, includeVenue, addVenue, learnVenueAliases, mergeVenue, unmergeVenue) where

import Citadel.App (App, Env (..))
import Citadel.Db (runDb)
import Citadel.Db.Papers qualified as Papers
import Citadel.Db.VenueAliases qualified as VenueAliases
import Citadel.Db.VenueTiers qualified as VenueTiers
import Citadel.Db.Venues qualified as Venues
import Citadel.Domain.Paper (VenuePaper (..))
import Citadel.Domain.Venue (learnAliases, resolveVenue)
import Citadel.Sources.SemanticScholar (VenuePage (..))
import Citadel.Sources.SemanticScholar qualified as SemanticScholar
import Citadel.Telemetry (logInfo, traced)
import Control.Monad (unless, when)
import Control.Monad.Reader (asks, liftIO)
import Data.Foldable (for_)
import Data.List (nub, sortOn)
import Data.Map.Strict qualified as Map
import Data.Maybe (catMaybes, listToMaybe)
import Data.Ord (Down (..))
import Data.Set qualified as Set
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

-- Relearned from scratch, so a mapping the papers no longer support disappears; papers at
-- source venues whose alias changed get their venue key again.
learnVenueAliases :: App ()
learnVenueAliases = traced "learn_venue_aliases" $ do
  before <- runDb VenueAliases.current
  runDb . VenueAliases.replaceLearned . learnAliases =<< runDb VenueAliases.cooccurrences
  after <- runDb VenueAliases.current
  let changed = Set.toList (Set.difference (Set.fromList before) (Set.fromList after) <> Set.difference (Set.fromList after) (Set.fromList before))
  logInfo ("Learned venue aliases: " <> showText (length after) <> ", " <> showText (length changed) <> " changed")
  refreshVenues [key | ("s2", key, _) <- changed] [key | ("openalex", key, _) <- changed]

-- For venues outside the Anthology that the sources name differently than each other or
-- than the Anthology, so the aliases can't be learned.
-- A target that is itself a Semantic Scholar name with an alias is merged into what it stands for.
mergeVenue :: Text -> Text -> App (Either Text ())
mergeVenue venue typed = traced "merge_venue" $ do
  aliases <- Map.fromList . map (\(source, key, v) -> ((source, key), v)) <$> runDb VenueAliases.current
  let target = resolveVenue aliases typed
  anthology <- runDb (VenueTiers.isAnthologyVenue venue)
  known <- runDb (VenueTiers.isVenue target)
  let problem
        | anthology = Just (venue <> " is an Anthology venue, its papers go by their Anthology id.")
        | not known = Just ("There is no venue " <> typed <> ".")
        | target == venue = Just (venue <> " already is " <> typed <> ".")
        | otherwise = Nothing
  case problem of
    Just message -> pure (Left message)
    Nothing -> do
      merged <- runDb (VenueAliases.mergeInto venue target)
      logInfo ("Marked " <> venue <> " the same as " <> target <> " (" <> showText (length merged) <> " source venues)")
      Right <$> refreshVenues [key | ("s2", key) <- merged] [key | ("openalex", key) <- merged]

-- The source venue may get a learned alias again.
unmergeVenue :: Text -> Text -> App ()
unmergeVenue source sourceId = traced "unmerge_venue" $ do
  removed <- runDb (VenueAliases.removeManual source sourceId)
  when removed $ do
    learnVenueAliases
    refreshVenues [sourceId | source == "s2"] [sourceId | source == "openalex"]

-- Recomputes the venue keys of papers at the given source venues, in chunks so a large
-- change doesn't lock many papers at once.
refreshVenues :: [Text] -> [Text] -> App ()
refreshVenues s2Venues oaSources = unless (null s2Venues && null oaSources) $ do
  papers <- runDb (Papers.atSourceVenues (nub s2Venues) (nub oaSources))
  for_ (chunksOf 1000 papers) (runDb . Papers.refreshDerived)
  where
    chunksOf n xs = if null xs then [] else take n xs : chunksOf n (drop n xs)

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
