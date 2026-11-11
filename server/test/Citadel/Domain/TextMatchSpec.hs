module Citadel.Domain.TextMatchSpec (spec) where

import Citadel.Domain.TextMatch
import Data.List (sortOn)
import Data.Ord (Down (..))
import Test.Hspec

spec :: Spec
spec = do
  describe "queryWords"
    $ it "splits as the database does: lowercased, at what is neither letter nor digit"
    $ queryWords "Pre-training, BERT's 3.5 Künkele!" `shouldBe` ["pre", "training", "bert", "s", "3", "5", "künkele"]

  describe "matchScore" $ do
    let score q = matchScore (queryWords q) "attention is all you need" "ashish vaswani noam shazeer"

    it "ranks the title over the authors over the abstract, a whole word over a prefix" $
      map fst (sortOn (Down . snd) [(q, score q) | q <- ["attention", "atten", "vaswani", "vas", "transformer"]])
        `shouldBe` ["attention", "atten", "vaswani", "vas", "transformer"]

    it "gives typing the start of a title the best match" $
      score "attention is all" `shouldSatisfy` (> score "need attention")

    it "stays within 0 and 1" $
      map score ["attention is all you need", "transformer", "", "!!"] `shouldBe` [1, 0.2, 0, 0]
