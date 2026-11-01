module Citadel.App (Env (..), App, runApp) where

import Control.Monad.Reader (ReaderT, runReaderT)
import Data.Text (Text)
import Hasql.Pool (Pool)
import Network.HTTP.Client (Manager)

data Env = Env
  { envPool :: Pool,
    envHttp :: Manager,
    envS2ApiKey :: Text
  }

type App = ReaderT Env IO

runApp :: Env -> App a -> IO a
runApp env app = runReaderT app env
