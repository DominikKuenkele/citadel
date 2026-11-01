module Citadel.Domain.ScoringSpec (spec) where

import Citadel.Domain.Scoring
import Citadel.Domain.Topic (Polarity (..))
import Data.Time (fromGregorian)
import Test.Hspec

spec :: Spec
spec = do
  describe "relevance" $ do
    it "ignores negative seeds that are less similar than the closest positive one" $
      relevance Similarity {positive = 0.8, negative = Just 0.6} `shouldBe` 0.8

    it "pushes down papers closer to a negative seed than to any positive one" $
      relevance Similarity {positive = 0.7, negative = Just 0.9} `shouldSatisfy` near 0.5

  describe "reachesTopic"
    $ it "requires the minimum fit, except for positive seeds"
    $ map (reachesTopic 0.9) [paper 1 (Just 0.95) Nothing, paper 2 (Just 0.85) Nothing, paper 3 (Just 0.5) (Just Positive)]
      `shouldBe` [True, False, True]

  describe "score" $ do
    let weights = Weights {topic = 0.6, recency = 0.3, citations = 0.1}

    it "scales topic fit between the best and the worst paper being scored" $
      map (componentValue "topic") (score today weights True [paper 1 (Just 0.95) Nothing, paper 2 (Just 0.90) Nothing, paper 3 (Just 0.85) Nothing])
        `shouldSatisfy` and . zipWith near [1, 0.5, 0]

    it "leaves topic fit out when no topic is selected" $
      map (.name) (concatMap (.components) (score today weights False [paper 1 Nothing Nothing]))
        `shouldBe` ["recency", "citations"]

    it "combines the components as their weighted mean" $
      map (.total) (score today Weights {topic = 0, recency = 1, citations = 1} False [paper 1 Nothing Nothing])
        `shouldSatisfy` all (near 0.5)
  where
    today = fromGregorian 2026 11 1
    paper paperId topicFit verdict =
      Signals
        { paperId,
          publishedOn = today,
          citationCount = Nothing,
          similarity = (\f -> Similarity {positive = f, negative = Nothing}) <$> topicFit,
          verdict,
          onReadingList = False
        }
    componentValue name scored = sum [c.value | c <- scored.components, c.name == name]
    near expected actual = abs (expected - actual) < 1e-9
