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
      map (fmap (\e -> (e.corpusId, e.venue, e.citationCount, length <$> e.embedding))) results
        `shouldBe` [Just (288656271, Nothing, 2, Just 3), Just (288654441, Nothing, 11, Just 3), Nothing]

  describe "parseCitations" $
    it "reads citation count and venue, keeping unknown papers as gaps" $ do
      results <- either (fail . show) pure . parseCitations =<< LBS.readFile "test/fixtures/s2-batch.json"
      results `shouldBe` [Just (Citations 2 Nothing), Just (Citations 11 Nothing), Nothing]
