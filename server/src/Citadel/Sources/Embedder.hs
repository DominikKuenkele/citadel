module Citadel.Sources.Embedder (Embedded (..), embed, currentModel) where

import Citadel.Sources.Http (Endpoint (..), send)
import Citadel.Telemetry (traced)
import Control.Exception (throwIO)
import Data.Aeson (object, withObject, (.:), (.=))
import Data.Aeson qualified as Aeson
import Data.Aeson.Types (parseEither)
import Data.Text (Text)
import Data.Text qualified as Text
import Network.HTTP.Client (RequestBody (..), method, parseRequest, requestBody, requestHeaders)

-- The vectors of the papers sent, in their order, and the model that made them.
data Embedded = Embedded
  { model :: Text,
    vectors :: [[Float]]
  }

-- Papers go in as title and abstract. A vector count that doesn't match would pair
-- vectors with the wrong papers, so it fails instead.
embed :: Endpoint -> [(Text, Text)] -> IO Embedded
embed endpoint papers = traced "embedder.embed" $ do
  request <- parseRequest (Text.unpack (endpoint.baseUrl <> "/embed"))
  body <-
    send
      endpoint.manager
      request
        { method = "POST",
          requestHeaders = [("Content-Type", "application/json")],
          requestBody = RequestBodyLBS (Aeson.encode (object ["papers" .= [object ["title" .= title, "abstract" .= abstract] | (title, abstract) <- papers]]))
        }
  embedded <- either (throwIO . userError) pure (Aeson.eitherDecode body >>= parseEither parse)
  if length embedded.vectors == length papers
    then pure embedded
    else throwIO (userError ("The embedder returned " <> show (length embedded.vectors) <> " vectors for " <> show (length papers) <> " papers"))
  where
    parse = withObject "embedded" $ \o -> Embedded <$> o .: "model" <*> o .: "vectors"

-- The model the embedder runs now; vectors made by any other one are made again.
currentModel :: Endpoint -> IO Text
currentModel endpoint = traced "embedder.health" $ do
  request <- parseRequest (Text.unpack (endpoint.baseUrl <> "/health"))
  body <- send endpoint.manager request
  either (throwIO . userError) pure (Aeson.eitherDecode body >>= parseEither (withObject "health" (.: "model")))
