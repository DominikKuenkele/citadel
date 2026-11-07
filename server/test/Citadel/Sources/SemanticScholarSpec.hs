module Citadel.Sources.SemanticScholarSpec (spec) where

import Citadel.Domain.AclId (aclIdText)
import Citadel.Domain.ArxivId (arxivIdText)
import Citadel.Domain.Paper (Citations (..), DatePrecision (..), Enrichment (..), VenuePaper (..))
import Citadel.Sources.SemanticScholar (VenuePage (..), parseCitations, parseEnrichments, parseVenuePage)
import Data.ByteString.Lazy qualified as LBS
import Data.Time (fromGregorian)
import Test.Hspec

spec :: Spec
spec = do
  describe "parseEnrichments" $ do
    it "decodes known papers with their ACL version, keeps unknown ones as gaps and drops arXiv as venue" $ do
      results <- either (fail . show) pure . parseEnrichments ["ARXIV:2605.19220", "ARXIV:2605.19196", "ARXIV:2605.00001"] =<< batchFixture
      map (fmap (\e -> (e.corpusId, aclIdText <$> e.aclId, e.venue, e.citationCount, e.authorHIndexes))) results
        `shouldBe` [ Just (288656271, Nothing, Nothing, 2, map Just [9, 11, 5, 9]),
                     Just (288654441, Just "2026.acl-long.12", Nothing, 11, map Just [4, 2, 7, 11, 3, 44, 17, 6]),
                     Nothing
                   ]

    it "matches an answer to a paper asked for by DOI, whatever the DOI's case" $ do
      results <- either (fail . show) pure . parseEnrichments ["DOI:10.48550/arxiv.2605.19196"] =<< batchFixture
      map (fmap (.corpusId)) results `shouldBe` [Just 288654441]

    it "matches answers to their papers when S2 leaves one out" $ do
      results <- either (fail . show) pure . parseEnrichments ["ARXIV:2605.19220", "ARXIV:2605.00002", "ACL:2026.acl-long.12", "ARXIV:2605.00001"] =<< batchFixture
      map (fmap (.corpusId)) results `shouldBe` [Just 288656271, Nothing, Just 288654441, Nothing]

  describe "parseCitations" $
    it "reads citation count, venue and author h-indexes, keeping unknown papers as gaps" $ do
      results <- either (fail . show) pure . parseCitations ["ARXIV:2605.19220", "ARXIV:2605.19196", "ARXIV:2605.00001"] =<< batchFixture
      map (fmap (\c -> (c.citationCount, c.venue, length c.authorHIndexes))) results
        `shouldBe` [Just (2, Nothing, 4), Just (11, Nothing, 8), Nothing]

  describe "parseVenuePage" $ do
    it "reads ids, dates and the continuation token of a venue search page" $ do
      page <- either (fail . show) pure . parseVenuePage =<< LBS.readFile "test/fixtures/s2-bulk.json"
      (page.total, page.token) `shouldBe` (1147, Just "NEXT")
      map (fmap (\p -> (p.corpusId, arxivIdText <$> p.arxivId, aclIdText <$> p.aclId, p.publishedOn, p.precision, p.abstract == Nothing))) page.papers
        `shouldBe` [ Just (278905343, Just "2505.19437", Nothing, fromGregorian 2025 5 26, DayPrecision, False),
                     Just (281387130, Nothing, Nothing, fromGregorian 2025 8 17, DayPrecision, False),
                     Just (282040607, Nothing, Nothing, fromGregorian 2025 1 1, YearPrecision, True)
                   ]

    it "reads each venue paper's DOI in lower case" $ do
      page <- either (fail . show) pure . parseVenuePage =<< LBS.readFile "test/fixtures/s2-bulk.json"
      map (fmap (.doi)) page.papers `shouldBe` map Just [Just "10.48550/arxiv.2505.19437", Just "10.21437/interspeech.2025-1865", Nothing]

batchFixture :: IO LBS.ByteString
batchFixture = LBS.readFile "test/fixtures/s2-batch.json"
