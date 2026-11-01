module Citadel.Web.Server (application) where

import Citadel.App (App, Env, runApp)
import Citadel.Db (runDb)
import Citadel.Db.Papers qualified as Papers
import Citadel.Telemetry (setHttpRoute)
import Citadel.Web.Api (Routes (..))
import Citadel.Web.Pages.Home (homePage)
import Control.Monad.IO.Class (liftIO)
import Data.Proxy (Proxy (..))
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
    { home = do
        setHttpRoute "/"
        homePage <$> runDb Papers.countPapers
    }
