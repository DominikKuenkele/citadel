module Citadel.Domain.ArxivIdSpec (spec) where

import Citadel.Domain.ArxivId (arxivIdText, parseArxivId)
import Test.Hspec

spec :: Spec
spec = describe "parseArxivId" $ do
  it "accepts identifiers with four- and five-digit numbers" $
    map (fmap arxivIdText . parseArxivId) ["2610.40563", "1706.03762"] `shouldBe` [Just "2610.40563", Just "1706.03762"]

  it "accepts pre-2007 identifiers with and without subject class" $
    map (fmap arxivIdText . parseArxivId) ["cmp-lg/9710001", "math.GT/0309136"]
      `shouldBe` [Just "cmp-lg/9710001", Just "math.GT/0309136"]

  it "drops the version suffix" $
    arxivIdText <$> parseArxivId "2610.40563v3" `shouldBe` Just "2610.40563"

  it "rejects malformed identifiers" $
    mapM_
      (\raw -> parseArxivId raw `shouldBe` Nothing)
      ["", "2610", "26101.40563", "2610.405", "abc.defgh", "2610.40563v", "cs/010100", "CS/0101001", "math.gt/0309136"]
