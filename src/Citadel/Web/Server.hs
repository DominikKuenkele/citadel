module Citadel.Web.Server (application) where

import Citadel.App (App, Env, runApp)
import Citadel.Db (runDb)
import Citadel.Db.Papers qualified as Papers
import Citadel.Db.ReadingList qualified as ReadingList
import Citadel.Db.Topics qualified as Topics
import Citadel.Db.Venues qualified as Venues
import Citadel.Db.Weights qualified as Weights
import Citadel.Domain.ArxivId (parseArxivId)
import Citadel.Domain.Paper (StoredPaper (..))
import Citadel.Domain.Scoring (Scored (..), Selection (..), Signals (..), Weights (..), score, selects, sortScored)
import Citadel.Domain.Topic (Polarity (..))
import Citadel.Pipeline.Topics qualified as Pipeline
import Citadel.Pipeline.Venues qualified as Pipeline.Venues
import Citadel.Telemetry (setHttpRoute)
import Citadel.Web.Api (Routes (..), SeedForm (..), TopicForm (..), VenueForm (..), WeightsForm (..))
import Citadel.Web.Controls (readingControl, seedControls)
import Citadel.Web.ListQuery (ListQuery (..), pageSize, parseListQuery)
import Citadel.Web.Pages.Papers (papersPage)
import Citadel.Web.Pages.ReadingList (readingListPage)
import Citadel.Web.Pages.Settings (settingsPage, venuesSection, weightsForm)
import Citadel.Web.Pages.Topics (topicsList, topicsPage)
import Control.Monad.IO.Class (liftIO)
import Data.Int (Int64)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Proxy (Proxy (..))
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (addDays, getCurrentTime, utctDay)
import Lucid (Html)
import Network.Wai (Application)
import Network.Wai.Application.Static (defaultWebAppSettings)
import Servant (NamedRoutes, hoistServer, serve, serveDirectoryWith)
import Servant.Server.Generic (AsServerT)
import WaiAppStatic.Types (MaxAge (..), StaticSettings (..))

application :: Env -> Application
application env = serve api (hoistServer api (liftIO . runApp env) server)
  where
    api = Proxy @(NamedRoutes Routes)

server :: Routes (AsServerT App)
server =
  Routes
    { papers = \search days topic minimum' sort page -> do
        setHttpRoute "/"
        let q = parseListQuery (Just 7) search days topic minimum' sort page
        stats <- runDb Papers.stats
        topics <- runDb Topics.listTopics
        (total, rows) <- listPapers False q
        pure (papersPage stats topics q total rows),
      readingList = \search topic minimum' sort page -> do
        setHttpRoute "/reading-list"
        let q = parseListQuery Nothing search Nothing topic minimum' sort page
        topics <- runDb Topics.listTopics
        (total, rows) <- listPapers True q
        pure (readingListPage topics q total rows),
      topics = do
        setHttpRoute "/topics"
        topicsPage <$> runDb Topics.listTopics <*> runDb Topics.listSeeds,
      createTopic = \form -> do
        setHttpRoute "/topics"
        let name = Text.strip form.name
        if Text.null name then topicsFragment (Just "Topic name is empty.") else runDb (Topics.createTopic name) >> topicsFragment Nothing,
      addSeed = \topicId form -> do
        setHttpRoute "/topics/{topicId}/seeds"
        case parseArxivId form.arxivId of
          Nothing -> topicsFragment (Just ("Not an arXiv ID: " <> form.arxivId))
          Just arxivId -> do
            found <- Pipeline.addSeed topicId arxivId
            topicsFragment (if found then Nothing else Just ("Not found on arXiv: " <> form.arxivId)),
      removeSeed = \topicId paperId -> do
        setHttpRoute "/topics/{topicId}/seeds/{paperId}"
        runDb (Topics.deleteSeed topicId paperId)
        topicsFragment Nothing,
      more = \topicId paperId -> do
        setHttpRoute "/topics/{topicId}/papers/{paperId}/more"
        setSeed topicId paperId Positive,
      less = \topicId paperId -> do
        setHttpRoute "/topics/{topicId}/papers/{paperId}/less"
        setSeed topicId paperId Negative,
      clearSeed = \topicId paperId -> do
        setHttpRoute "/topics/{topicId}/papers/{paperId}/seed"
        runDb (Topics.deleteSeed topicId paperId)
        pure (seedControls topicId paperId Nothing),
      readLater = \paperId -> do
        setHttpRoute "/reading-list/{paperId}"
        runDb (ReadingList.add paperId)
        pure (readingControl paperId True),
      unreadLater = \paperId -> do
        setHttpRoute "/reading-list/{paperId}"
        runDb (ReadingList.remove paperId)
        pure (readingControl paperId False),
      settings = do
        setHttpRoute "/settings"
        settingsPage <$> runDb Weights.loadWeights <*> runDb Venues.overview,
      saveSettings = \form -> do
        setHttpRoute "/settings"
        let weights = Weights {topic = max 0 form.topic, recency = max 0 form.recency, citations = max 0 form.citations, authors = max 0 form.authors}
        runDb (Weights.saveWeights weights)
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
      static = serveDirectoryWith (defaultWebAppSettings "static") {ssMaxAge = MaxAgeSeconds 0}
    }

listPapers :: Bool -> ListQuery -> App (Int, [(Scored, StoredPaper)])
listPapers readingListOnly q = do
  today <- utctDay <$> liftIO getCurrentTime
  weights <- runDb Weights.loadWeights
  everything <- runDb (Papers.signals q.topicId q.search)
  let selection =
        Selection
          { publishedSince = (\d -> addDays (1 - d) today) <$> q.days,
            readingListOnly,
            searching = isJust q.search,
            minRelevance = q.topicId *> q.minRelevance
          }
      selected = filter (selects selection) (score today weights (isJust q.topicId) everything)
      -- The lazy merge sort only orders as far as the requested page needs.
      visible = take pageSize (drop ((q.page - 1) * pageSize) (sortScored q.sortBy selected))
  details <- runDb (Papers.papersByIds (map (.signals.paperId) visible))
  let byId = Map.fromList [(p.paperId, p) | p <- details]
  pure (length selected, [(s, p) | s <- visible, Just p <- [Map.lookup s.signals.paperId byId]])

topicsFragment :: Maybe Text -> App (Html ())
topicsFragment message = topicsList message <$> runDb Topics.listTopics <*> runDb Topics.listSeeds

setSeed :: Int64 -> Int64 -> Polarity -> App (Html ())
setSeed topicId paperId polarity = do
  runDb (Topics.setSeed topicId paperId polarity)
  pure (seedControls topicId paperId (Just polarity))
