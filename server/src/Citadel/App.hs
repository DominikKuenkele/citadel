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
    -- arXiv serves its PDFs from another host than its OAI interface.
    envArxivPdf :: Endpoint,
    envEmbedder :: Endpoint,
    envSemanticScholar :: SemanticScholar.Client,
    envOpenAlex :: OpenAlex.Client,
    envDevUser :: Maybe Text,
    envImportLimit :: Maybe Int,
    envPdfDir :: FilePath,
    envWebDir :: FilePath
  }

type App = ReaderT Env IO

runApp :: Env -> App a -> IO a
runApp env app = runReaderT app env
