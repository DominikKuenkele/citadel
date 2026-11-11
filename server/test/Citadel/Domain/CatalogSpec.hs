module Citadel.Domain.CatalogSpec (spec) where

import Citadel.Domain.Catalog
import Data.Time (fromGregorian)
import Test.Hspec
import Prelude hiding (lookup)

spec :: Spec
spec = do
  describe "update" $ do
    it "changes stored papers, keeping the others" $
      toList (update [(paper 2) {citationCount = Just 9, venueKey = Just "emnlp"}] [] stored)
        `shouldBe` [paper 1, (paper 2) {citationCount = Just 9, venueKey = Just "emnlp"}, paper 3]

    it "takes a changed title or authors" $
      fmap (\p -> (p.titleWords, p.authorWords)) (lookup 1 (update [(paper 1) {titleWords = "new title", authorWords = "ada lovelace"}] [] stored))
        `shouldBe` Just ("new title", "ada lovelace")

    it "adds new papers in order and drops removed ones" $
      map (.paperId) (toList (update [paper 4, paper 0] [2] stored)) `shouldBe` [0, 1, 3, 4]

    it "keeps what it doesn't know as missing" $
      lookup 1 (update [(paper 1) {citationCount = Nothing, authorReputation = Nothing, venueKey = Nothing}] [] stored)
        `shouldBe` Just (paper 1) {citationCount = Nothing, authorReputation = Nothing, venueKey = Nothing}

  describe "catalogPaper"
    $ it "lowercases the title and authors for matching"
    $ (\p -> (p.titleWords, p.authorWords)) (catalogPaper 1 (fromGregorian 2026 1 1) Nothing Nothing Nothing False "BERT for Künkele" ["Ada Lovelace", "Alan Turing"])
      `shouldBe` ("bert for künkele", "ada lovelace alan turing")

  describe "collectionScale"
    $ it "takes the highest rate and reputation of the papers not only an import knows"
    $ collectionScale (\_ _ cited -> cited) (fromGregorian 2026 1 1) (fromList [(paper 1) {citationCount = Just 50}, (paper 3) {citationCount = Just 900, authorReputation = Just 9}])
      `shouldBe` CollectionScale {highestRate = 50, bestReputation = 1.5}
  where
    stored = fromList [paper 3, paper 1, paper 2]
    paper paperId =
      CatalogPaper
        { paperId,
          publishedOn = fromGregorian 2026 1 (fromIntegral paperId + 1),
          citationCount = Just (fromIntegral paperId * 10),
          authorReputation = Just 1.5,
          venueKey = Just "acl",
          imported = paperId == 3,
          titleWords = "paper " <> show' paperId,
          authorWords = "someone"
        }
    show' = \case 0 -> "zero"; 1 -> "one"; 2 -> "two"; 3 -> "three"; _ -> "more"
