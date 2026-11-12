module Citadel.Sources.Http (Endpoint (..), HttpStatusError (..), SourceUnreachable (..), unreachable, send, sendOnce, sendConditional) where

import Citadel.Telemetry (annotate, count, markFailed, tracedCall)
import Control.Concurrent (threadDelay)
import Control.Exception (Exception (..), handle, throwIO)
import Control.Monad (when)
import Data.ByteString (ByteString)
import Data.ByteString.Lazy qualified as LBS
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (decodeUtf8Lenient)
import Network.HTTP.Client (HttpException (..), HttpExceptionContent (..), Manager, Request, Response, host, httpLbs, method, path, requestHeaders, responseBody, responseHeaders, responseStatus)
import Network.HTTP.Types (Status (..))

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

sendConditional :: Manager -> Request -> Maybe ByteString -> IO (Maybe (Maybe ByteString, LBS.ByteString))
sendConditional manager request etag = do
  response <- sendWithRetry manager request {requestHeaders = [("If-None-Match", e) | Just e <- [etag]] <> requestHeaders request}
  pure $
    if statusCode (responseStatus response) == 304
      then Nothing
      else Just (lookup "ETag" (responseHeaders response), responseBody response)

-- Its lane asks again after a 429 or a 5xx.
sendOnce :: Manager -> Request -> IO LBS.ByteString
sendOnce manager request = do
  response <- attempt manager request
  let code = statusCode (responseStatus response)
  if code < 300
    then responseBody response <$ counted request "ok" code
    else counted request (if code == 429 || code >= 500 then "retried" else "failed") code >> throwIO (failure response)

-- arXiv occasionally 503s, and often succeeds when asked again after a short pause.
sendWithRetry :: Manager -> Request -> IO (Response LBS.ByteString)
sendWithRetry manager request = go (0 :: Int) (0 :: Int)
  where
    go limited failing = do
      response <- attempt manager request
      case statusCode (responseStatus response) of
        code
          | code < 300 || code == 304 -> response <$ counted request "ok" code
          | code == 429 && limited < 4 -> retried code limited >> go (limited + 1) failing
          | code >= 500 && failing < 4 -> retried code failing >> go limited (failing + 1)
          | otherwise -> counted request "failed" code >> throwIO (failure response)
    retried code n = counted request "retried" code >> threadDelay (2 ^ (n + 1) * 1000000)

-- The span leaves out the query string, which can carry a source's key.
attempt :: Manager -> Request -> IO (Response LBS.ByteString)
attempt manager request = tracedCall (decodeUtf8Lenient (method request) <> " " <> server) $ do
  annotate "http.request.method" (decodeUtf8Lenient (method request))
  annotate "server.address" server
  annotate "url.path" (decodeUtf8Lenient (path request))
  response <-
    handle
      (\e -> count "citadel.source.requests" [("host", server), ("outcome", "unreachable"), ("status", "")] >> throwIO (unreachable e))
      (httpLbs request {requestHeaders = ("User-Agent", "citadel") : requestHeaders request} manager)
  let code = statusCode (responseStatus response)
  annotate "http.response.status_code" code
  annotate "http.response.body.size" (fromIntegral (LBS.length (responseBody response)) :: Int)
  when (code >= 400) (markFailed (Text.pack (show code)))
  pure response
  where
    server = decodeUtf8Lenient (host request)

counted :: Request -> Text -> Int -> IO ()
counted request outcome code = count "citadel.source.requests" [("host", decodeUtf8Lenient (host request)), ("outcome", outcome), ("status", Text.pack (show code))]

failure :: Response LBS.ByteString -> HttpStatusError
failure response = HttpStatusError (statusCode (responseStatus response)) (responseBody response)
