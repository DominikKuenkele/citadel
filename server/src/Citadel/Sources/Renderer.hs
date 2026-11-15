module Citadel.Sources.Renderer (render) where

import Citadel.Sources.Http (Endpoint (..), HttpStatusError (..), send)
import Citadel.Telemetry (traced)
import Control.Exception (throwIO, try)
import Data.Aeson (object, withObject, (.:), (.=))
import Data.Aeson qualified as Aeson
import Data.Aeson.Types (parseMaybe)
import Data.ByteString.Base64 qualified as Base64
import Data.ByteString.Lazy qualified as LBS
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (decodeUtf8)
import Network.HTTP.Client (RequestBody (..), method, parseRequest, requestBody, requestHeaders)

-- Annotations the renderer can't read, say from a newer firmware, are refused rather than
-- failing, so the step goes on with the others.
render :: Endpoint -> LBS.ByteString -> LBS.ByteString -> IO (Either Text LBS.ByteString)
render endpoint pdf annotations = traced "renderer.render" $ do
  request <- parseRequest (Text.unpack (endpoint.baseUrl <> "/render"))
  answer <-
    try $
      send
        endpoint.manager
        request
          { method = "POST",
            requestHeaders = [("Content-Type", "application/json")],
            requestBody = RequestBodyLBS (Aeson.encode (object ["pdf" .= encoded pdf, "annotations" .= encoded annotations]))
          }
  case answer of
    Right rendered -> pure (Right rendered)
    Left (HttpStatusError 422 body) -> pure (Left (maybe "unreadable" id (Aeson.decode body >>= parseMaybe (withObject "error" (.: "error")))))
    Left problem -> throwIO problem
  where
    encoded = decodeUtf8 . Base64.encode . LBS.toStrict
