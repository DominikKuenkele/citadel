module Citadel.App (Env (..), App, runApp) where

import Citadel.Sources.Http (Endpoint)
import Citadel.Sources.OpenAlex qualified as OpenAlex
import Citadel.Sources.SemanticScholar qualified as SemanticScholar
import Control.Monad.Reader (ReaderT, runReaderT)
import Data.Text (Text)
import Hasql.Pool (Pool)

data Env = Env
  { envPool :: Pool,
    envArxiv :: Endpoint,
    envAnthology :: Endpoint,
    envEmbedder :: Endpoint,
    envSemanticScholar :: SemanticScholar.Client,
    envOpenAlex :: OpenAlex.Client,
    envDevUser :: Maybe Text,
    envImportLimit :: Maybe Int
  }

type App = ReaderT Env IO

runApp :: Env -> App a -> IO a
runApp env app = runReaderT app env
