module Citadel.Web.Server (application) where

import Citadel.App (App, Env, runApp)
import Citadel.Db (runDb)
import Citadel.Db.Papers (Stats (..))
import Citadel.Db.Papers qualified as Papers
import Citadel.Db.Topics qualified as Topics
import Citadel.Domain.ArxivId (parseArxivId)
import Citadel.Domain.Digest (rankByTopic)
import Citadel.Domain.Topic (Polarity (..))
import Citadel.Pipeline.Topics qualified as Pipeline
import Citadel.Telemetry (setHttpRoute)
import Citadel.Web.Api (Routes (..), SeedForm (..), TopicForm (..))
import Citadel.Web.Pages.Digest (digestPage, verdictBadge)
import Citadel.Web.Pages.Saved (savedPage)
import Citadel.Web.Pages.Topics (topicsList, topicsPage)
import Control.Monad.IO.Class (liftIO)
import Data.Int (Int64)
import Data.Maybe (fromMaybe)
import Data.Proxy (Proxy (..))
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (addDays, getCurrentTime, utctDay)
import Lucid (Html)
import Network.Wai (Application)
import Servant (NamedRoutes, hoistServer, serve)
import Servant.Server.Generic (AsServerT)

application :: Env -> Application
application env = serve api (hoistServer api (liftIO . runApp env) server)
  where
    api = Proxy @(NamedRoutes Routes)

server :: Routes (AsServerT App)
server =
  Routes
    { digest = \requestedFrom requestedTo -> do
        setHttpRoute "/"
        stats <- runDb Papers.stats
        today <- utctDay <$> liftIO getCurrentTime
        let to = fromMaybe (fromMaybe today stats.latestPublication) requestedTo
            from = fromMaybe (addDays (-6) to) requestedFrom
        topics <- runDb Topics.listTopics
        ranked <- rankByTopic digestSize <$> runDb (Papers.candidates from to)
        pure (digestPage stats from to topics ranked),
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
      save = \topicId paperId -> do
        setHttpRoute "/topics/{topicId}/papers/{paperId}/save"
        judge topicId paperId Positive,
      dismiss = \topicId paperId -> do
        setHttpRoute "/topics/{topicId}/papers/{paperId}/dismiss"
        judge topicId paperId Negative,
      saved = do
        setHttpRoute "/saved"
        savedPage <$> runDb Papers.savedPapers
    }
  where
    digestSize = 20

topicsFragment :: Maybe Text -> App (Html ())
topicsFragment message = topicsList message <$> runDb Topics.listTopics <*> runDb Topics.listSeeds

judge :: Int64 -> Int64 -> Polarity -> App (Html ())
judge topicId paperId polarity = do
  runDb (Topics.recordVerdict topicId paperId polarity)
  pure (verdictBadge polarity)
