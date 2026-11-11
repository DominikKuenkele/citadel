module Citadel.Sources.Embedder (Embedded (..), embed, embedQuery, currentModel) where

import Citadel.Sources.Http (Endpoint (..), send)
import Citadel.Telemetry (traced)
import Control.Exception (throwIO)
import Data.Aeson (object, withObject, (.:), (.=))
import Data.Aeson qualified as Aeson
import Data.Aeson.Types (Parser, parseEither)
import Data.Text (Text)
import Data.Text qualified as Text
import Network.HTTP.Client (RequestBody (..), method, parseRequest, requestBody, requestHeaders)

data Embedded = Embedded
  { model :: Text,
    vectors :: [[Float]]
  }

-- A vector count that doesn't match would pair vectors with the wrong papers, so it fails
-- instead.
embed :: Endpoint -> [(Text, Text)] -> IO Embedded
embed endpoint papers = traced "embedder.embed" $ do
  embedded <-
    post endpoint "/embed" (object ["papers" .= [object ["title" .= title, "abstract" .= abstract] | (title, abstract) <- papers]]) $
      withObject "embedded" (\o -> Embedded <$> o .: "model" <*> o .: "vectors")
  if length embedded.vectors == length papers
    then pure embedded
    else throwIO (userError ("The embedder returned " <> show (length embedded.vectors) <> " vectors for " <> show (length papers) <> " papers"))

embedQuery :: Endpoint -> Text -> IO (Text, [Float])
embedQuery endpoint query =
  traced "embedder.query" . post endpoint "/query" (object ["query" .= query]) $
    withObject "query" (\o -> (,) <$> o .: "model" <*> o .: "vector")

post :: Endpoint -> Text -> Aeson.Value -> (Aeson.Value -> Parser a) -> IO a
post endpoint path content parse = do
  request <- parseRequest (Text.unpack (endpoint.baseUrl <> path))
  body <-
    send
      endpoint.manager
      request
        { method = "POST",
          requestHeaders = [("Content-Type", "application/json")],
          requestBody = RequestBodyLBS (Aeson.encode content)
        }
  either (throwIO . userError) pure (Aeson.eitherDecode body >>= parseEither parse)

currentModel :: Endpoint -> IO Text
currentModel endpoint = traced "embedder.health" $ do
  request <- parseRequest (Text.unpack (endpoint.baseUrl <> "/health"))
  body <- send endpoint.manager request
  either (throwIO . userError) pure (Aeson.eitherDecode body >>= parseEither (withObject "health" (.: "model")))
