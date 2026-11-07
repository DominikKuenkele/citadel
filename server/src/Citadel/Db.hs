module Citadel.Db (acquirePool, runDb) where

import Citadel.App (App, Env (..))
import Control.Exception (throwIO)
import Control.Monad.Reader (asks, liftIO)
import Data.Text (Text)
import Hasql.Connection.Settings qualified as Settings
import Hasql.OpenTelemetry qualified as HasqlOtel
import Hasql.Pool (Pool)
import Hasql.Pool qualified as Pool
import Hasql.Pool.Config qualified as Pool.Config
import Hasql.Session (Session)
import Pqi.Ffi qualified

acquirePool :: Text -> IO Pool
acquirePool url =
  Pool.acquire (HasqlOtel.traced Pqi.Ffi.adapter) $
    Pool.Config.settings
      [ Pool.Config.size 10,
        Pool.Config.staticConnectionSettings (Settings.connectionString url)
      ]

runDb :: Session a -> App a
runDb session = do
  pool <- asks envPool
  liftIO (Pool.use pool session >>= either throwIO pure)
