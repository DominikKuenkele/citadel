module Citadel.Web.Headers (securityHeaders, pagePolicy) where

import Control.Exception (try)
import Crypto.Hash.SHA256 qualified as SHA256
import Data.ByteString (ByteString)
import Data.ByteString qualified as BS
import Data.ByteString.Base64 qualified as Base64
import Network.HTTP.Types (Header, hContentType)
import Network.Wai (Middleware, mapResponseHeaders, responseHeaders)
import System.FilePath ((</>))

-- The client's page runs scripts of its own inline, SvelteKit's start and the theme's, which are
-- allowed by their hashes and nothing else. Read with each page, so a new build of the client
-- needs no restart. PDFs are left alone, as a policy keeps browsers from showing them.
securityHeaders :: FilePath -> Middleware
securityHeaders webDir app request respond = app request $ \response -> do
  let html = maybe False ("text/html" `BS.isPrefixOf`) (lookup hContentType (responseHeaders response))
  page <- if html then either (const "" :: IOError -> ByteString) id <$> try (BS.readFile (webDir </> "index.html")) else pure ""
  respond (mapResponseHeaders (<> headers html page) response)
  where
    headers :: Bool -> ByteString -> [Header]
    headers html page =
      [("X-Content-Type-Options", "nosniff"), ("Referrer-Policy", "same-origin")]
        <> [("Content-Security-Policy", pagePolicy page) | html]

pagePolicy :: ByteString -> ByteString
pagePolicy page =
  BS.intercalate
    "; "
    [ "default-src 'self'",
      "script-src 'self'" <> foldMap (\script -> " 'sha256-" <> Base64.encode (SHA256.hash script) <> "'") (inlineScripts page),
      "style-src 'self' 'unsafe-inline'",
      "img-src 'self' data:",
      "connect-src 'self'",
      "frame-ancestors 'none'",
      "base-uri 'self'",
      "form-action 'self'"
    ]

inlineScripts :: ByteString -> [ByteString]
inlineScripts page = case BS.breakSubstring "<script>" page of
  (_, rest)
    | BS.null rest -> []
    | otherwise ->
        let (script, after) = BS.breakSubstring "</script>" (BS.drop (BS.length "<script>") rest)
         in script : inlineScripts after
