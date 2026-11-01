module Citadel.Domain.DigestSpec (spec) where

import Citadel.Domain.ArxivId (parseArxivId)
import Citadel.Domain.Digest (Candidate (..), Similarity (..), belongsTo, relevance)
import Citadel.Domain.Paper (StoredPaper (..))
import Citadel.Domain.Topic (Polarity (..))
import Data.Maybe (fromJust)
import Test.Hspec

spec :: Spec
spec = do
  describe "relevance" $ do
    it "ignores negative seeds that are less similar than the closest positive one" $
      relevance Similarity {positive = 0.8, negative = Just 0.6} `shouldBe` 0.8

    it "pushes down papers closer to a negative seed than to any positive one" $
      relevance Similarity {positive = 0.7, negative = Just 0.9} `shouldSatisfy` (\r -> abs (r - 0.5) < 1e-9)

  describe "belongsTo" $ do
    it "requires the minimum relevance for the given topic" $
      map (\c -> belongsTo 0.9 1 c) [candidate 1 0.95 Nothing, candidate 1 0.85 Nothing, candidate 2 0.95 Nothing]
        `shouldBe` [True, False, False]

    it "always counts positive seeds of the topic" $
      belongsTo 0.9 1 (candidate 1 0.5 (Just Positive)) `shouldBe` True

candidate :: Int -> Double -> Maybe Polarity -> Candidate
candidate topicId positive verdict =
  Candidate
    { topicId = fromIntegral topicId,
      paper =
        StoredPaper
          { paperId = 1,
            arxivId = fromJust (parseArxivId "2610.40563"),
            title = "",
            abstract = "",
            authors = [],
            comment = Nothing,
            venue = Nothing,
            tldr = Nothing,
            citationCount = Nothing
          },
      similarity = Similarity {positive, negative = Nothing},
      verdict,
      onReadingList = False
    }
