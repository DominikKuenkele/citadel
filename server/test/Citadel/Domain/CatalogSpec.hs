module Citadel.Domain.CatalogSpec (spec) where

import Citadel.Domain.Catalog
import Data.Map.Strict qualified as Map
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

    it "keeps a paper changed and read again as it is, and ignores a removal read again" $
      let once = update [(paper 4) {citationCount = Just 7}] [2] stored
       in map (.paperId) (toList (update [(paper 4) {citationCount = Just 7}] [2] once)) `shouldBe` map (.paperId) (toList once)

    it "adds new papers in order and drops removed ones" $
      map (.paperId) (toList (update [paper 4, paper 0] [2] stored)) `shouldBe` [0, 1, 3, 4]

    it "keeps what it doesn't know as missing" $
      lookup 1 (update [(paper 1) {citationCount = Nothing, authorReputation = Nothing, venueKey = Nothing}] [] stored)
        `shouldBe` Just (paper 1) {citationCount = Nothing, authorReputation = Nothing, venueKey = Nothing}

  describe "catalogPaper"
    $ it "lowercases the title and authors for matching"
    $ (\p -> (p.titleWords, p.authorWords)) (catalogPaper (paper 1) {titleWords = "BERT for Künkele", authorWords = "Ada Lovelace"})
      `shouldBe` ("bert for künkele", "ada lovelace")

  describe "venueSummaries"
    $ it "counts each venue's papers, whether one is in the Anthology, and names its first proceedings"
    $ venueSummaries (update [(paper 4) {venueKey = Just "emnlp"}, (paper 5) {venueKey = Just "acl", inAnthology = True, proceedings = Just "ACL 2026"}] [] stored)
      `shouldBe` Map.fromList [("acl", VenueSummary 4 True (Just "ACL 2026")), ("emnlp", VenueSummary 1 False Nothing)]

  describe "s2VenueCounts"
    $ it "counts each Semantic Scholar venue's papers and those of them in the Anthology"
    $ s2VenueCounts (fromList [(paper 1) {s2Venue = Just "ACL"}, (paper 2) {s2Venue = Just "ACL", inAnthology = True}, paper 3])
      `shouldBe` Map.fromList [("ACL", (2, 1))]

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
          inAnthology = False,
          proceedings = Nothing,
          s2Venue = Nothing,
          titleWords = "paper " <> show' paperId,
          authorWords = "someone"
        }
    show' = \case 0 -> "zero"; 1 -> "one"; 2 -> "two"; 3 -> "three"; _ -> "more"
