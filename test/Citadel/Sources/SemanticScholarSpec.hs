module Citadel.Sources.SemanticScholarSpec (spec) where

import Citadel.Domain.Paper (Citations (..), Enrichment (..))
import Citadel.Sources.SemanticScholar (parseCitations, parseEnrichments)
import Data.ByteString.Lazy qualified as LBS
import Test.Hspec

spec :: Spec
spec = do
  describe "parseEnrichments" $
    it "decodes known papers, keeps unknown ones as gaps and drops arXiv as venue" $ do
      results <- either (fail . show) pure . parseEnrichments =<< LBS.readFile "test/fixtures/s2-batch.json"
      map (fmap (\e -> (e.corpusId, e.venue, e.citationCount, length <$> e.embedding, e.authorHIndexes))) results
        `shouldBe` [ Just (288656271, Nothing, 2, Just 3, map Just [9, 11, 5, 9]),
                     Just (288654441, Nothing, 11, Just 3, map Just [4, 2, 7, 11, 3, 44, 17, 6]),
                     Nothing
                   ]

  describe "parseCitations" $
    it "reads citation count, venue and author h-indexes, keeping unknown papers as gaps" $ do
      results <- either (fail . show) pure . parseCitations =<< LBS.readFile "test/fixtures/s2-batch.json"
      map (fmap (\c -> (c.citationCount, c.venue, length c.authorHIndexes))) results
        `shouldBe` [Just (2, Nothing, 4), Just (11, Nothing, 8), Nothing]
