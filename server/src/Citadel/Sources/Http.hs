module Citadel.Sources.Http (Endpoint (..), HttpStatusError (..), SourceUnreachable (..), unreachable, send, sendConditional) where

import Citadel.Telemetry (count)
import Control.Concurrent (threadDelay)
import Control.Exception (Exception (..), handle, throwIO)
import Data.ByteString (ByteString)
import Data.ByteString.Lazy qualified as LBS
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (decodeUtf8Lenient)
import Network.HTTP.Client (HttpException (..), HttpExceptionContent (..), Manager, Request, Response, host, httpLbs, requestHeaders, responseBody, responseHeaders, responseStatus)
import Network.HTTP.Types (Status (..))

-- Where a source is reached; the end-to-end tests point it at a local fake.
data Endpoint = Endpoint
  { manager :: Manager,
    baseUrl :: Text
  }

data HttpStatusError = HttpStatusError Int LBS.ByteString
  deriving stock (Show)

instance Exception HttpStatusError

-- A failed request's own description carries its URL and headers, and with them the sources'
-- keys, into the logs and the status page. This one names only the host and what went wrong.
data SourceUnreachable = SourceUnreachable Text Text
  deriving stock (Show)

instance Exception SourceUnreachable where
  displayException (SourceUnreachable to problem) = Text.unpack ("Could not reach " <> to <> ": " <> problem)

unreachable :: HttpException -> SourceUnreachable
unreachable = \case
  HttpExceptionRequest request content -> SourceUnreachable (decodeUtf8Lenient (host request)) (problem content)
  InvalidUrlException _ reason -> SourceUnreachable "a source" (Text.pack ("invalid URL, " <> reason))
  where
    problem = \case
      ConnectionFailure _ -> "the connection failed"
      ConnectionTimeout -> "the connection timed out"
      ResponseTimeout -> "it did not answer in time"
      content -> Text.takeWhile (/= ' ') (Text.pack (show content))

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
      response <- handle (\e -> counted "unreachable" "" >> throwIO (unreachable e)) (httpLbs request {requestHeaders = ("User-Agent", "citadel") : requestHeaders request} manager)
      case statusCode (responseStatus response) of
        code
          | code < 300 || code == 304 -> response <$ counted "ok" (code' code)
          | retryable code && attempt < 4 -> do
              counted "retried" (code' code)
              threadDelay (2 ^ (attempt + 1) * 1000000)
              go (attempt + 1)
          | otherwise -> counted "failed" (code' code) >> throwIO (failure response)
    counted outcome code = count "citadel.source.requests" [("host", decodeUtf8Lenient (host request)), ("outcome", outcome), ("status", code)]
    code' = Text.pack . show
    retryable code = code == 429 || code >= 500
    failure :: Response LBS.ByteString -> HttpStatusError
    failure response = HttpStatusError (statusCode (responseStatus response)) (responseBody response)
