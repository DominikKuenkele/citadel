module Citadel.Config (Config (..), loadConfig) where

import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import System.Environment (lookupEnv)
import Text.Read (readMaybe)

data Config = Config
  { databaseUrl :: Text,
    httpPort :: Int,
    s2ApiKey :: Text,
    oaApiKey :: Text,
    -- Stands in for the auth proxy's user locally; never set behind the proxy.
    devUser :: Maybe Text,
    importLimit :: Maybe Int,
    citationRefresh :: Bool,
    embedderUrl :: Text,
    rendererUrl :: Text,
    pdfDir :: FilePath,
    webDir :: FilePath
  }

loadConfig :: IO Config
loadConfig = do
  url <- maybe defaultDatabaseUrl Text.pack <$> lookupEnv "DATABASE_URL"
  port <- lookupEnv "PORT" >>= maybe (pure 8080) parsePort
  apiKey <- lookupEnv "S2_API_KEY" >>= maybe (fail "S2_API_KEY is required") (pure . Text.pack)
  oaApiKey <- lookupEnv "OA_API_KEY" >>= maybe (fail "OA_API_KEY is required") (pure . Text.pack)
  devUser <- fmap Text.pack <$> lookupEnv "DEV_USER"
  importLimit <- lookupEnv "IMPORT_LIMIT" >>= traverse (\raw -> maybe (fail ("IMPORT_LIMIT is not a number: " <> raw)) pure (readMaybe raw))
  citationRefresh <- lookupEnv "CITATION_REFRESH" >>= maybe (pure True) parseSwitch
  embedderUrl <- maybe "http://localhost:8000" Text.pack <$> lookupEnv "EMBEDDER_URL"
  rendererUrl <- maybe "http://localhost:8001" Text.pack <$> lookupEnv "RENDERER_URL"
  pdfDir <- fromMaybe "data/pdfs" <$> lookupEnv "PDF_DIR"
  webDir <- fromMaybe "../client/build" <$> lookupEnv "WEB_DIR"
  pure (Config url port apiKey oaApiKey devUser importLimit citationRefresh embedderUrl rendererUrl pdfDir webDir)
  where
    parsePort raw = maybe (fail ("PORT is not a number: " <> raw)) pure (readMaybe raw)
    parseSwitch = \case
      "on" -> pure True
      "off" -> pure False
      raw -> fail ("CITATION_REFRESH is neither on nor off: " <> raw)

defaultDatabaseUrl :: Text
defaultDatabaseUrl = "postgres://citadel:citadel@localhost:5432/citadel"
