module Citadel.Sources.Http (Endpoint (..), HttpStatusError (..), send, sendConditional) where

import Control.Concurrent (threadDelay)
import Control.Exception (Exception, throwIO)
import Data.ByteString (ByteString)
import Data.ByteString.Lazy qualified as LBS
import Data.Text (Text)
import Network.HTTP.Client (Manager, Request, Response, httpLbs, requestHeaders, responseBody, responseHeaders, responseStatus)
import Network.HTTP.Types (Status (..))

-- Where a source is reached; the end-to-end tests point it at a local fake.
data Endpoint = Endpoint
  { manager :: Manager,
    baseUrl :: Text
  }

data HttpStatusError = HttpStatusError Int LBS.ByteString
  deriving stock (Show)

instance Exception HttpStatusError

send :: Manager -> Request -> IO LBS.ByteString
send manager request = responseBody <$> sendWithRetry manager request

-- Nothing when the resource still has the given ETag; otherwise its new ETag and body.
sendConditional :: Manager -> Request -> Maybe ByteString -> IO (Maybe (Maybe ByteString, LBS.ByteString))
sendConditional manager request etag = do
  response <- sendWithRetry manager request {requestHeaders = [("If-None-Match", e) | Just e <- [etag]] <> requestHeaders request}
  pure $
    if statusCode (responseStatus response) == 304
      then Nothing
      else Just (lookup "ETag" (responseHeaders response), responseBody response)

-- Semantic Scholar answers 429 even below its documented rate limit, and arXiv
-- occasionally 503s; both succeed when retried after a pause.
sendWithRetry :: Manager -> Request -> IO (Response LBS.ByteString)
sendWithRetry manager request = go (0 :: Int)
  where
    go attempt = do
      response <- httpLbs request {requestHeaders = ("User-Agent", "citadel") : requestHeaders request} manager
      case statusCode (responseStatus response) of
        code
          | code < 300 || code == 304 -> pure response
          | retryable code && attempt < 4 -> do
              threadDelay (2 ^ (attempt + 1) * 1000000)
              go (attempt + 1)
          | otherwise -> throwIO (failure response)
    retryable code = code == 429 || code >= 500
    failure :: Response LBS.ByteString -> HttpStatusError
    failure response = HttpStatusError (statusCode (responseStatus response)) (responseBody response)
