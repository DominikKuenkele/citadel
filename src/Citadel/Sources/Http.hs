module Citadel.Sources.Http (HttpStatusError (..), send) where

import Control.Concurrent (threadDelay)
import Control.Exception (Exception, throwIO)
import Data.ByteString.Lazy qualified as LBS
import Network.HTTP.Client (Manager, Request, Response, httpLbs, requestHeaders, responseBody, responseStatus)
import Network.HTTP.Types (Status (..))

data HttpStatusError = HttpStatusError Int LBS.ByteString
  deriving stock (Show)

instance Exception HttpStatusError

-- Semantic Scholar answers 429 even below its documented rate limit, and arXiv
-- occasionally 503s; both succeed when retried after a pause.
send :: Manager -> Request -> IO LBS.ByteString
send manager request = go (0 :: Int)
  where
    go attempt = do
      response <- httpLbs request {requestHeaders = ("User-Agent", "citadel") : requestHeaders request} manager
      case statusCode (responseStatus response) of
        code
          | code < 300 -> pure (responseBody response)
          | retryable code && attempt < 4 -> do
              threadDelay (2 ^ (attempt + 1) * 1000000)
              go (attempt + 1)
          | otherwise -> throwIO (failure response)
    retryable code = code == 429 || code >= 500
    failure :: Response LBS.ByteString -> HttpStatusError
    failure response = HttpStatusError (statusCode (responseStatus response)) (responseBody response)
