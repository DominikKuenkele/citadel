module Citadel.App (Env (..), Cache (..), newCache, App, runApp) where

import Citadel.Db.Papers (Stats)
import Citadel.Domain.Catalog (Catalog)
import Citadel.Domain.Fits (Fits)
import Citadel.Domain.Vectors (Vectors)
import Citadel.Sources.Http (Endpoint)
import Citadel.Sources.OpenAlex qualified as OpenAlex
import Citadel.Sources.SemanticScholar qualified as SemanticScholar
import Control.Concurrent.MVar (MVar, newMVar)
import Control.Monad.Reader (ReaderT, runReaderT)
import Data.IORef (IORef, newIORef)
import Data.Int (Int64)
import Data.Map.Strict (Map)
import Data.Text (Text)
import Data.Time (UTCTime)
import Hasql.Pool (Pool)

data Env = Env
  { envPool :: Pool,
    envArxiv :: Endpoint,
    envAnthology :: Endpoint,
    envArxivPdf :: Endpoint,
    envEmbedder :: Endpoint,
    envRenderer :: Endpoint,
    envSemanticScholar :: SemanticScholar.Client,
    envOpenAlex :: OpenAlex.Client,
    envDevUser :: Maybe Text,
    envImportLimit :: Maybe Int,
    envCitationRefresh :: Bool,
    envPdfDir :: FilePath,
    envWebDir :: FilePath,
    envCache :: Cache
  }

data Cache = Cache
  { catalog :: MVar (Maybe (UTCTime, Catalog)),
    vectors :: MVar (Maybe (UTCTime, Vectors)),
    fits :: MVar (Map Int64 (UTCTime, (Fits, (Double, Double)))),
    stats :: MVar (Maybe (UTCTime, (Maybe Text, Stats))),
    statsViewed :: IORef (Maybe UTCTime)
  }

newCache :: IO Cache
newCache = Cache <$> newMVar Nothing <*> newMVar Nothing <*> newMVar mempty <*> newMVar Nothing <*> newIORef Nothing

type App = ReaderT Env IO

runApp :: Env -> App a -> IO a
runApp env app = runReaderT app env
