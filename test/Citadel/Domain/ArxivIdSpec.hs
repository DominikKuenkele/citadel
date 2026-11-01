module Citadel.Domain.ArxivIdSpec (spec) where

import Citadel.Domain.ArxivId (arxivIdText, parseArxivId)
import Test.Hspec

spec :: Spec
spec = describe "parseArxivId" $ do
  it "accepts five-digit identifiers" $
    arxivIdText <$> parseArxivId "2610.40563" `shouldBe` Just "2610.40563"

  it "accepts four-digit identifiers" $
    arxivIdText <$> parseArxivId "1706.03762" `shouldBe` Just "1706.03762"

  it "drops the version suffix" $
    arxivIdText <$> parseArxivId "2610.40563v3" `shouldBe` Just "2610.40563"

  it "rejects malformed identifiers" $
    mapM_
      (\raw -> parseArxivId raw `shouldBe` Nothing)
      ["", "2610", "26101.40563", "2610.405", "abc.defgh", "2610.40563v", "cs/0101001"]
