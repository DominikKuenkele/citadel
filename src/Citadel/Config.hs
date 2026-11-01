module Citadel.Config (Config (..), loadConfig) where

import Data.Text (Text)
import Data.Text qualified as Text
import System.Environment (lookupEnv)
import Text.Read (readMaybe)

data Config = Config
  { databaseUrl :: Text,
    httpPort :: Int,
    s2ApiKey :: Text
  }

loadConfig :: IO Config
loadConfig = do
  url <- maybe defaultDatabaseUrl Text.pack <$> lookupEnv "DATABASE_URL"
  port <- lookupEnv "PORT" >>= maybe (pure 8080) parsePort
  apiKey <- lookupEnv "S2_API_KEY" >>= maybe (fail "S2_API_KEY is required") (pure . Text.pack)
  pure (Config url port apiKey)
  where
    parsePort raw = maybe (fail ("PORT is not a number: " <> raw)) pure (readMaybe raw)

defaultDatabaseUrl :: Text
defaultDatabaseUrl = "postgres://citadel:citadel@localhost:5432/citadel"
