module Citadel.Web.Server (application) where

import Citadel.App (App, Env (..), runApp)
import Citadel.Db (runDb)
import Citadel.Db.Papers qualified as Papers
import Citadel.Db.ReadingList qualified as ReadingList
import Citadel.Db.Runs qualified as Runs
import Citadel.Db.Stars qualified as Stars
import Citadel.Db.Topics qualified as Topics
import Citadel.Db.Users qualified as Users
import Citadel.Db.VenueTiers qualified as VenueTiers
import Citadel.Db.Venues qualified as Venues
import Citadel.Db.Weights qualified as Weights
import Citadel.Domain.Paper (PaperRef (..), StoredPaper (..), parsePaperRef)
import Citadel.Domain.Scoring (Scored (..), Selection (..), Shelf (..), Signals (..), Weights (..), score, selects, sortScored)
import Citadel.Domain.Topic (Polarity (..), Topic (..))
import Citadel.Domain.User (UserId)
import Citadel.Domain.Venue (parseTier)
import Citadel.Pipeline.Topics qualified as Pipeline
import Citadel.Pipeline.Venues qualified as Pipeline.Venues
import Citadel.Telemetry (setHttpRoute)
import Citadel.Web.Api (Api, Routes (..), SeedForm (..), SeedTopicForm (..), TierForm (..), TopicForm (..), VenueForm (..), WeightsForm (..))
import Citadel.Web.Controls (readingControl, seedControls, seededAs, starControl)
import Citadel.Web.ListQuery (ListQuery (..), pageSize, parseListQuery)
import Citadel.Web.Pages.Library (libraryPage, shelfPath)
import Citadel.Web.Pages.Papers (papersPage)
import Citadel.Web.Pages.Settings (settingsPage, tierRow, tierTable, venuesSection, weightsForm)
import Citadel.Web.Pages.Status (statusPage)
import Citadel.Web.Pages.Topics (topicsList, topicsPage)
import Control.Applicative ((<|>))
import Control.Monad (mfilter)
import Control.Monad.Except (ExceptT (..))
import Control.Monad.Reader (asks, liftIO)
import Data.Int (Int64)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust)
import Data.Proxy (Proxy (..))
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (addDays, getCurrentTime, utctDay)
import Lucid (Html)
import Network.Wai (Application)
import Network.Wai.Application.Static (defaultWebAppSettings)
import Servant (Handler (..), ServerError, err401, hoistServer, serve, serveDirectoryWith)
import Servant.Server.Generic (AsServerT)
import UnliftIO.Exception (throwIO, try)
import WaiAppStatic.Types (MaxAge (..), StaticSettings (..))

application :: Env -> Application
application env = serve api (hoistServer api (Handler . ExceptT . try @_ @ServerError . runApp env) server)
  where
    api = Proxy @Api

-- The user is only looked up by the handlers that need one, so static files don't hit the db.
server :: Maybe Text -> Maybe Text -> Routes (AsServerT App)
server subject username =
  Routes
    { papers = \query -> do
        setHttpRoute "/"
        let q = parseListQuery (Just 7) query
        user <- signedIn
        topics <- runDb (Topics.listTopics user)
        (total, rows) <- listPapers user Nothing q
        pure (papersPage topics q total rows),
      toRead = shelfList ToRead,
      starred = shelfList Starred,
      topics = do
        setHttpRoute "/topics"
        user <- signedIn
        topicsPage <$> runDb (Topics.listTopics user) <*> runDb (Topics.listSeeds user),
      createTopic = \form -> do
        setHttpRoute "/topics"
        user <- signedIn
        let name = Text.strip form.name
        if Text.null name then topicsFragment user (Just "Topic name is empty.") else runDb (Topics.createTopic user name) >> topicsFragment user Nothing,
      addSeed = \topicId form -> do
        setHttpRoute "/topics/{topicId}/seeds"
        user <- signedIn
        case parsePaperRef form.paper of
          Nothing -> topicsFragment user (Just ("Not an arXiv or ACL Anthology id: " <> form.paper))
          Just ref -> do
            found <- Pipeline.addSeed user topicId ref
            topicsFragment user (if found then Nothing else Just (notFound ref <> form.paper)),
      removeSeed = \topicId paperId -> do
        setHttpRoute "/topics/{topicId}/seeds/{paperId}"
        user <- signedIn
        runDb (Topics.deleteSeed user topicId paperId)
        topicsFragment user Nothing,
      more = \topicId paperId -> do
        setHttpRoute "/topics/{topicId}/papers/{paperId}/more"
        signedIn >>= \user -> setSeed user topicId paperId Positive,
      less = \topicId paperId -> do
        setHttpRoute "/topics/{topicId}/papers/{paperId}/less"
        signedIn >>= \user -> setSeed user topicId paperId Negative,
      clearSeed = \topicId paperId -> do
        setHttpRoute "/topics/{topicId}/papers/{paperId}/seed"
        user <- signedIn
        runDb (Topics.deleteSeed user topicId paperId)
        pure (seedControls topicId paperId Nothing),
      seedPaper = \paperId form -> do
        setHttpRoute "/papers/{paperId}/seed"
        user <- signedIn
        topics <- runDb (Topics.listTopics user)
        case [t | t <- topics, t.topicId == form.topic] of
          [] -> pure mempty
          topic : _ -> do
            runDb (Topics.setSeed user topic.topicId paperId Positive)
            Pipeline.enrichSeed paperId
            pure (seededAs topic.name),
      readLater = \paperId -> do
        setHttpRoute "/library/to-read/{paperId}"
        user <- signedIn
        runDb (ReadingList.add user paperId)
        pure (readingControl paperId True),
      doneReading = \paperId -> do
        setHttpRoute "/library/to-read/{paperId}"
        user <- signedIn
        runDb (ReadingList.remove user paperId)
        pure (readingControl paperId False),
      star = \paperId -> do
        setHttpRoute "/library/starred/{paperId}"
        user <- signedIn
        runDb (Stars.add user paperId)
        pure (starControl paperId True),
      unstar = \paperId -> do
        setHttpRoute "/library/starred/{paperId}"
        user <- signedIn
        runDb (Stars.remove user paperId)
        pure (starControl paperId False),
      status = do
        setHttpRoute "/status"
        statusPage <$> runDb Papers.stats <*> runDb Runs.lastRuns <*> runDb Venues.overview,
      settings = do
        setHttpRoute "/settings"
        user <- signedIn
        settingsPage <$> runDb (Weights.loadWeights user) <*> runDb (VenueTiers.tierRows Nothing) <*> runDb Venues.overview,
      saveSettings = \form -> do
        setHttpRoute "/settings"
        let weights = Weights {topic = max 0 form.topic, recency = max 0 form.recency, citations = max 0 form.citations, authors = max 0 form.authors, venue = max 0 form.venue}
        user <- signedIn
        runDb (Weights.saveWeights user weights)
        pure (weightsForm True weights),
      -- The URLs carry no version, so a long max-age would keep old CSS after a
      -- deploy; max-age=0 makes browsers revalidate via ETag and mostly get a 304.
      includeVenue = \form -> do
        setHttpRoute "/settings/venues/include"
        result <- Pipeline.Venues.includeVenue form.name
        venuesSection (either Just (const Nothing) result) <$> runDb Venues.overview,
      excludeVenue = \form -> do
        setHttpRoute "/settings/venues/exclude"
        runDb (Venues.exclude form.name)
        venuesSection Nothing <$> runDb Venues.overview,
      addVenue = \form -> do
        setHttpRoute "/settings/venues/add"
        result <- Pipeline.Venues.addVenue form.name
        venuesSection (Just (either id id result)) <$> runDb Venues.overview,
      tiers = \search -> do
        setHttpRoute "/settings/tiers"
        tierTable <$> runDb (VenueTiers.tierRows (mfilter (not . Text.null) (Text.strip <$> search))),
      setTier = \form -> do
        setHttpRoute "/settings/tiers"
        runDb (VenueTiers.setTier form.venue (parseTier form.tier))
        rows <- runDb (VenueTiers.tierRows (Just form.venue))
        pure (foldMap (tierRow True) [r | r <- rows, r.venue == form.venue]),
      static = serveDirectoryWith (defaultWebAppSettings "static") {ssMaxAge = MaxAgeSeconds 0}
    }
  where
    shelfList shelf query = do
      setHttpRoute (shelfPath shelf)
      let q = parseListQuery Nothing query
      user <- signedIn
      topics <- runDb (Topics.listTopics user)
      (total, rows) <- listPapers user (Just shelf) q
      pure (libraryPage shelf topics q total rows)
    signedIn = do
      devUser <- asks envDevUser
      case subject <|> devUser of
        Nothing -> throwIO err401
        Just s -> runDb (Users.signIn s (fromMaybe s (username <|> devUser)))

listPapers :: UserId -> Maybe Shelf -> ListQuery -> App (Int, [(Scored, StoredPaper)])
listPapers user shelf q = do
  today <- utctDay <$> liftIO getCurrentTime
  weights <- runDb (Weights.loadWeights user)
  everything <- runDb (Papers.signals user q.topicId q.search)
  let selection =
        Selection
          { -- The later start wins when both a period and a start date are set; Nothing sorts first.
            publishedFrom = max ((\d -> addDays (1 - d) today) <$> q.days) q.from,
            publishedTo = q.to,
            shelf,
            searching = isJust q.search,
            minRelevance = q.topicId *> q.minRelevance
          }
      selected = filter (selects selection) (score today weights (isJust q.topicId) everything)
      -- The lazy merge sort only orders as far as the requested page needs.
      visible = take pageSize (drop ((q.page - 1) * pageSize) (sortScored q.sortBy q.direction selected))
  details <- runDb (Papers.papersByIds (map (.signals.paperId) visible))
  let byId = Map.fromList [(p.paperId, p) | p <- details]
  pure (length selected, [(s, p) | s <- visible, Just p <- [Map.lookup s.signals.paperId byId]])

notFound :: PaperRef -> Text
notFound = \case
  ByArxiv _ -> "Not found on arXiv: "
  ByAcl _ -> "Not in the ACL Anthology: "

topicsFragment :: UserId -> Maybe Text -> App (Html ())
topicsFragment user message = topicsList message <$> runDb (Topics.listTopics user) <*> runDb (Topics.listSeeds user)

setSeed :: UserId -> Int64 -> Int64 -> Polarity -> App (Html ())
setSeed user topicId paperId polarity = do
  runDb (Topics.setSeed user topicId paperId polarity)
  Pipeline.enrichSeed paperId
  pure (seedControls topicId paperId (Just polarity))
