module Citadel.Domain.PaperSpec (spec) where

import Citadel.Domain.Paper (weightedHIndex)
import Test.Hspec

spec :: Spec
spec = describe "weightedHIndex" $ do
  it "weights the first author most, the last less and everyone in between least" $
    weightedHIndex [Just 10, Just 0, Just 20] `shouldSatisfy` near ((1.0 * 10 + 0.4 * 0 + 0.8 * 20) / 2.2)

  it "counts unknown h-indexes as zero and a single author fully" $
    map weightedHIndex [[Just 10, Nothing], [Just 7], []] `shouldSatisfy` and . zipWith near [10 / 1.8, 7, 0]
  where
    near expected actual = abs (expected - actual) < 1e-9
