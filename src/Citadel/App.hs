module Citadel.App (Env (..), App, runApp) where

import Control.Monad.Reader (ReaderT, runReaderT)
import Hasql.Pool (Pool)

newtype Env = Env
  { envPool :: Pool
  }

type App = ReaderT Env IO

runApp :: Env -> App a -> IO a
runApp env app = runReaderT app env
