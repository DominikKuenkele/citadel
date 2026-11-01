module Citadel.Domain.PaperSpec (spec) where

import Citadel.Domain.AclId (parseAclId)
import Citadel.Domain.ArxivId (parseArxivId)
import Citadel.Domain.Paper (PaperIds (..), PaperRef (..), parsePaperRef, semanticScholarRef, weightedHIndex)
import Test.Hspec

spec :: Spec
spec = do
  describe "parsePaperRef" $ do
    it "reads arXiv ids and links, without their version" $
      map
        parsePaperRef
        ["2605.19220", "arXiv:2605.19220v2", "https://arxiv.org/abs/2605.19220v2", "arxiv.org/pdf/2605.19220.pdf", "cmp-lg/9710001"]
        `shouldBe` map (fmap ByArxiv . parseArxivId) ["2605.19220", "2605.19220", "2605.19220", "2605.19220", "cmp-lg/9710001"]

    it "reads Anthology ids and links of both schemes" $
      map parsePaperRef ["2024.acl-long.1", "https://aclanthology.org/2024.acl-long.1/", "https://aclanthology.org/P19-1001.pdf"]
        `shouldBe` map (fmap ByAcl . parseAclId) ["2024.acl-long.1", "2024.acl-long.1", "P19-1001"]

    it "rejects anything else" $
      map parsePaperRef ["", "attention is all you need", "https://example.org/paper/1"] `shouldBe` [Nothing, Nothing, Nothing]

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
