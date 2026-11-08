module Citadel.Web.HeadersSpec (spec) where

import Citadel.Web.Headers (pagePolicy)
import Data.ByteString qualified as BS
import Test.Hspec

spec :: Spec
spec = describe "the page's security policy" $
  it "allows the page's own inline scripts by their hashes, and no others" $ do
    let page = "<html><script>start()</script><script src=\"/a.js\"></script><script>theme()</script></html>"
        policy = pagePolicy page
    -- The sha256 of start() and of theme(), in base64.
    policy `shouldSatisfy` BS.isInfixOf "script-src 'self' 'sha256-DIm7WJS6ZKDYe5qFLPy+h4JFI9Bol5QmYC57mt3Fb00=' 'sha256-Rfr3GgHZFiXm+TmNr+li+0sZ4J9FGllo8jsXcJF5XZ8=';"
    policy `shouldSatisfy` BS.isInfixOf "frame-ancestors 'none'"
    pagePolicy "" `shouldSatisfy` BS.isInfixOf "script-src 'self';"
