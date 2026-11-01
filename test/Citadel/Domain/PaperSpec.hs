module Citadel.Domain.PaperSpec (spec) where

import Citadel.Domain.AclId (parseAclId)
import Citadel.Domain.ArxivId (parseArxivId)
import Citadel.Domain.Paper (PaperIds (..), semanticScholarRef, weightedHIndex)
import Test.Hspec

spec :: Spec
spec = do
  describe "semanticScholarRef"
    $ it "prefers the arXiv id, then the Anthology id, then the corpus id"
    $ map
      semanticScholarRef
      [ PaperIds {arxivId = parseArxivId "2605.19196", aclId = parseAclId "2024.acl-long.1", corpusId = Just 1},
        PaperIds {arxivId = Nothing, aclId = parseAclId "2024.acl-long.1", corpusId = Just 1},
        PaperIds {arxivId = Nothing, aclId = Nothing, corpusId = Just 288654441},
        PaperIds {arxivId = Nothing, aclId = Nothing, corpusId = Nothing}
      ]
      `shouldBe` [Just "ARXIV:2605.19196", Just "ACL:2024.acl-long.1", Just "CorpusId:288654441", Nothing]

  describe "weightedHIndex" $ do
    it "weights the first author most, the last less and everyone in between least" $
      weightedHIndex [Just 10, Just 0, Just 20] `shouldSatisfy` near ((1.0 * 10 + 0.4 * 0 + 0.8 * 20) / 2.2)

    it "counts unknown h-indexes as zero and a single author fully" $
      map weightedHIndex [[Just 10, Nothing], [Just 7], []] `shouldSatisfy` and . zipWith near [10 / 1.8, 7, 0]
  where
    near expected actual = abs (expected - actual) < 1e-9
