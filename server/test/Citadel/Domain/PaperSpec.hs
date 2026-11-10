module Citadel.Domain.PaperSpec (spec) where

import Citadel.Domain.AclId (parseAclId)
import Citadel.Domain.ArxivId (parseArxivId)
import Citadel.Domain.Paper (Derived (..), PaperIds (..), PaperRef (..), Reported (..), derive, parseDoi, parsePaperRef, semanticScholarRef, weightedHIndex)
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

  describe "parseDoi" $
    it "takes DOIs in lower case, also from links and after doi:, and nothing else" $ do
      parseDoi " 10.1162/COLI_a_00239 " `shouldBe` Just "10.1162/coli_a_00239"
      parseDoi "doi:10.1162/coli_a_00239" `shouldBe` Just "10.1162/coli_a_00239"
      parseDoi "https://doi.org/10.18653/v1/K15-1001" `shouldBe` Just "10.18653/v1/k15-1001"
      parseDoi "https://aclanthology.org/K15-1001" `shouldBe` Nothing

  describe "semanticScholarRef"
    $ it "prefers the corpus id once known, then the arXiv id, then the Anthology id"
    $ map
      semanticScholarRef
      [ PaperIds {arxivId = parseArxivId "2605.19196", aclId = parseAclId "2024.acl-long.1", corpusId = Just 288654441},
        PaperIds {arxivId = parseArxivId "2605.19196", aclId = parseAclId "2024.acl-long.1", corpusId = Nothing},
        PaperIds {arxivId = Nothing, aclId = parseAclId "2024.acl-long.1", corpusId = Nothing},
        PaperIds {arxivId = Nothing, aclId = Nothing, corpusId = Nothing}
      ]
      `shouldBe` [Just "CorpusId:288654441", Just "ARXIV:2605.19196", Just "ACL:2024.acl-long.1", Nothing]

  describe "derive" $ do
    let reported citations hIndexes = Reported {citations, hIndexes, venueName = Nothing, venueId = Nothing}
        none = reported Nothing Nothing

    it "takes the higher citation count, or the only one" $
      map (\(a, b) -> (derive mempty Nothing Nothing a b).citationCount) [(reported (Just 10) Nothing, reported (Just 5) Nothing), (reported (Just 3) Nothing, reported (Just 8) Nothing), (none, reported (Just 4) Nothing), (none, none)]
        `shouldBe` [Just 10, Just 8, Just 4, Nothing]

    it "takes the higher h-index per author position when both lists line up" $
      (derive mempty Nothing Nothing (reported Nothing (Just [Just 10, Just 3])) (reported Nothing (Just [Just 5, Just 20]))).authorHIndexes
        `shouldBe` Just [Just 10, Just 20]

    it "keeps a missing h-index from one source unless the other knows it" $
      (derive mempty Nothing Nothing (reported Nothing (Just [Nothing, Just 3])) (reported Nothing (Just [Just 7, Nothing]))).authorHIndexes
        `shouldBe` Just [Just 7, Just 3]

    it "uses Semantic Scholar's list when the lists don't line up, or OpenAlex's without one or with an empty one" $
      map
        (\(a, b) -> (derive mempty Nothing Nothing a b).authorHIndexes)
        [(reported Nothing (Just [Just 1, Just 2]), reported Nothing (Just [Just 9])), (none, reported Nothing (Just [Just 9])), (reported Nothing (Just []), reported Nothing (Just [Just 9])), (none, none)]
        `shouldBe` [Just [Just 1, Just 2], Just [Just 9], Just [Just 9], Nothing]

    it "weights the derived h-indexes into the author reputation" $
      (derive mempty Nothing Nothing (reported Nothing (Just [Just 10, Just 3])) (reported Nothing (Just [Just 5, Just 20]))).authorReputation
        `shouldSatisfy` maybe False (near ((10 + 0.8 * 20) / 1.8))

  describe "weightedHIndex" $ do
    it "weights the first author most, the last less and everyone in between least" $
      weightedHIndex [Just 10, Just 0, Just 20] `shouldSatisfy` near ((1.0 * 10 + 0.4 * 0 + 0.8 * 20) / 2.2)

    it "counts unknown h-indexes as zero and a single author fully" $
      map weightedHIndex [[Just 10, Nothing], [Just 7], []] `shouldSatisfy` and . zipWith near [10 / 1.8, 7, 0]
  where
    near expected actual = abs (expected - actual) < 1e-9
