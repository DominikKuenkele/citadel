module Citadel.Domain.DigestSpec (spec) where

import Citadel.Domain.Digest (Similarity (..), relevance)
import Test.Hspec

spec :: Spec
spec = describe "relevance" $ do
  it "ignores dismissed papers that are less similar than the closest saved one" $
    relevance Similarity {positive = 0.8, negative = Just 0.6} `shouldBe` 0.8

  it "pushes down papers closer to a dismissed paper than to any saved one" $
    relevance Similarity {positive = 0.7, negative = Just 0.9} `shouldSatisfy` (\r -> abs (r - 0.5) < 1e-9)
