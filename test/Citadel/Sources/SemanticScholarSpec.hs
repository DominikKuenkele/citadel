module Citadel.Sources.SemanticScholarSpec (spec) where

import Citadel.Domain.Paper (Enrichment (..))
import Citadel.Sources.SemanticScholar (parseBatch)
import Data.ByteString.Lazy qualified as LBS
import Test.Hspec

spec :: Spec
spec = describe "parseBatch" $
  it "decodes known papers, keeps unknown ones as gaps and drops arXiv as venue" $ do
    results <- either (fail . show) pure . parseBatch =<< LBS.readFile "test/fixtures/s2-batch.json"
    map (fmap (\e -> (e.corpusId, e.venue, e.citationCount, length <$> e.embedding))) results
      `shouldBe` [Just (288656271, Nothing, 2, Just 3), Just (288654441, Nothing, 11, Just 3), Nothing]
