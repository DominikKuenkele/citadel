module Citadel.Sources.HttpSpec (spec) where

import Citadel.Sources.Http (unreachable)
import Control.Exception (displayException)
import Data.List (isInfixOf)
import Network.HTTP.Client (HttpException (..), HttpExceptionContent (..), parseRequest_, requestHeaders, setQueryString)
import Test.Hspec

spec :: Spec
spec = describe "a source that can't be reached" $
  it "is described without the request, and so without the keys in it" $ do
    let request = setQueryString [("api_key", Just "secret-one")] (parseRequest_ "https://api.openalex.org/works")
        failed = HttpExceptionRequest request {requestHeaders = [("x-api-key", "secret-two")]} ConnectionTimeout
        described = displayException (unreachable failed)
    described `shouldBe` "Could not reach api.openalex.org: the connection timed out"
    described `shouldNotSatisfy` ("secret" `isInfixOf`)
