module Citadel.Db (acquirePool, runDb, inTransaction) where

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
import Hasql.Transaction (Transaction)
import Hasql.Transaction.Sessions qualified as Transaction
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

-- For changes that must land together, such as vectors and the topic fits made from them.
inTransaction :: Transaction a -> Session a
inTransaction = Transaction.transaction Transaction.ReadCommitted Transaction.Write
