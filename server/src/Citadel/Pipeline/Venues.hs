module Citadel.Pipeline.Venues (harvestVenues, includeVenue, addVenue, learnVenueAliases, mergeVenue, unmergeVenue, tierRows, mergeTargets, venuesMatching, venueOverview) where

import Citadel.App (App, Env (..), runApp)
import Citadel.Db (runDb)
import Citadel.Db.Papers qualified as Papers
import Citadel.Db.VenueAliases qualified as VenueAliases
import Citadel.Db.VenueTiers (TierRow (..))
import Citadel.Db.VenueTiers qualified as VenueTiers
import Citadel.Db.Venues (VenueRow (..))
import Citadel.Db.Venues qualified as Venues
import Citadel.Domain.Catalog (VenueSummary (..))
import Citadel.Domain.Catalog qualified as Catalog
import Citadel.Domain.Paper (VenuePaper (..))
import Citadel.Domain.Venue (learnAliases, resolveVenue)
import Citadel.Pipeline.Papers (currentCatalog)
import Citadel.Sources.SemanticScholar (VenuePage (..))
import Citadel.Sources.SemanticScholar qualified as SemanticScholar
import Citadel.Telemetry (logInfo, traced)
import Control.Exception (try)
import Control.Monad (join, unless, when)
import Control.Monad.Reader (ask, asks, liftIO)
import Data.Foldable (for_)
import Data.Functor ((<&>))
import Data.Int (Int64)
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
          page <- liftIO (SemanticScholar.searchVenue client SemanticScholar.Background query sinceYear token)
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

unmergeVenue :: Text -> Text -> App ()
unmergeVenue source sourceId = traced "unmerge_venue" $ do
  removed <- runDb (VenueAliases.removeManual source sourceId)
  when removed $ do
    learnVenueAliases
    refreshVenues [sourceId | source == "s2"] [sourceId | source == "openalex"]

-- In chunks, so a large change doesn't lock many papers at once.
refreshVenues :: [Text] -> [Text] -> App ()
refreshVenues s2Venues oaSources = unless (null s2Venues && null oaSources) $ do
  papers <- runDb (Papers.atSourceVenues (nub s2Venues) (nub oaSources))
  for_ (chunksOf 1000 papers) (runDb . Papers.refreshDerived)
  where
    chunksOf n xs = if null xs then [] else take n xs : chunksOf n (drop n xs)

-- The venue filter splits on commas, so a name containing one is searched by the first
-- comma-free alternate name that actually finds papers.
includeVenue :: Text -> App (Either Text ())
includeVenue name = traced "include_venue" $ unlessBusy (includeBy name)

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
        page <- liftIO (SemanticScholar.searchVenue client SemanticScholar.Interactive candidate Nothing Nothing)
        if page.total > 0 then pure (Just candidate) else firstSearchable client rest

addVenue :: Text -> App (Either Text Text)
addVenue typed = traced "add_venue" $ unlessBusy $ do
  client <- asks envSemanticScholar
  page <- liftIO (SemanticScholar.searchVenue client SemanticScholar.Interactive query Nothing Nothing)
  case mostCommonVenue page of
    Nothing -> pure (Left ("Semantic Scholar has no papers for \"" <> query <> "\"."))
    Just name -> do
      runDb (Venues.include name query)
      pure (Right ("Added " <> name <> " (" <> showText page.total <> " papers in Semantic Scholar)."))
  where
    query = Text.strip typed
    mostCommonVenue page =
      fst <$> listToMaybe (sortOn (Down . snd) (Map.toList (Map.fromListWith (+) [(p.venue, 1 :: Int) | Just p <- page.papers])))

unlessBusy :: App (Either Text a) -> App (Either Text a)
unlessBusy action = do
  env <- ask
  liftIO (try (runApp env action)) <&> either (\SemanticScholar.Busy -> Left "Semantic Scholar is busy just now; try again in a minute.") id

showText :: (Show a) => a -> Text
showText = Text.pack . show

-- Rated venues first, then those with the most papers; a search matches the key or the
-- proceedings title.
tierRows :: Maybe Text -> App [TierRow]
tierRows search = do
  summaries <- Catalog.venueSummaries <$> currentCatalog
  rated <- runDb VenueTiers.ratedVenues
  let matches venue example = maybe True (\q -> any (Text.isInfixOf (Text.toCaseFold q) . Text.toCaseFold) (venue : maybe [] pure example)) search
      rows =
        take 40 . sortOn (\(venue, summary, tier) -> (null tier, Down (maybe 0 (.papers) summary), venue)) $
          [ (venue, summary, Map.lookup venue rated)
          | venue <- Set.toList (Map.keysSet summaries <> Map.keysSet rated),
            let summary = Map.lookup venue summaries,
            matches venue (summary >>= (.example))
          ]
  aliases <- runDb (VenueTiers.aliasesOf [venue | (venue, _, _) <- rows])
  pure
    [ TierRow
        { venue,
          example = summary >>= (.example),
          papers = maybe 0 (.papers) summary,
          inAnthology = any (.inAnthology) summary,
          tier,
          aliases = Map.findWithDefault [] venue aliases
        }
    | (venue, summary, tier) <- rows
    ]

-- The Anthology's venues and the rated ones.
mergeTargets :: App [Text]
mergeTargets = do
  summaries <- Catalog.venueSummaries <$> currentCatalog
  rated <- runDb VenueTiers.ratedVenues
  pure (Set.toList (Map.keysSet (Map.filter (.inAnthology) summaries) <> Map.keysSet rated))

-- Those whose key starts with the text first.
venuesMatching :: Text -> App [(Text, Maybe Text, Int64)]
venuesMatching text = do
  summaries <- Catalog.venueSummaries <$> currentCatalog
  let q = Text.toCaseFold text
      found = [(venue, s.example, s.papers) | (venue, s) <- Map.toList summaries, any (Text.isInfixOf q . Text.toCaseFold) (venue : maybe [] pure s.example)]
  pure (take 20 (sortOn (\(venue, _, papers) -> (not (q `Text.isPrefixOf` Text.toCaseFold venue), Down papers)) found))

-- Included venues first, then those Semantic Scholar places the most papers at.
venueOverview :: App [VenueRow]
venueOverview = do
  counts <- Catalog.s2VenueCounts <$> currentCatalog
  included <- Map.fromList <$> runDb Venues.harvested
  pure . take 100 . sortOn (\v -> (not v.included, Down v.papers, v.name)) $
    [ VenueRow {name, papers, viaAnthology, included = Map.member name included, harvestedAt = join (Map.lookup name included)}
    | name <- Set.toList (Map.keysSet counts <> Map.keysSet included),
      let (papers, viaAnthology) = Map.findWithDefault (0, 0) name counts
    ]
