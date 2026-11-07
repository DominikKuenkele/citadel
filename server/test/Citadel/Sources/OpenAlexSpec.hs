module Citadel.Sources.OpenAlexSpec (spec) where

import Citadel.Domain.AclId (parseAclId)
import Citadel.Domain.ArxivId (parseArxivId)
import Citadel.Domain.Paper (PaperIds (..))
import Citadel.Sources.OpenAlex (Work (..), parseHIndexes, parseWorks, refsFor)
import Data.ByteString.Lazy qualified as LBS
import Test.Hspec

spec :: Spec
spec = do
  describe "parseWorks" $ do
    it "reads a preprint filed under its published version with every id it answers to" $ do
      works <- either (fail . show) pure . parseWorks =<< LBS.readFile "test/fixtures/openalex-works.json"
      map (\w -> (w.workId, w.refs, w.citationCount, w.venue)) works
        `shouldBe` [ ("W4385186956", ["doi:10.18653/v1/2023.eacl-demo.27", "acl:2023.eacl-demo.27", "arxiv:2303.05392"], 12, Just "Conference of the European Chapter of the Association for Computational Linguistics"),
                     ("W4361188984", ["arxiv:2303.13780"], 20, Nothing)
                   ]

    it "keeps authors without an OpenAlex id in their position" $ do
      works <- either (fail . show) pure . parseWorks =<< LBS.readFile "test/fixtures/openalex-works.json"
      map (.authorIds) (take 1 works) `shouldBe` [[Just "A5051808238", Nothing, Just "A5036860076", Just "A5036790226"]]

  describe "parseHIndexes" $
    it "reads each author's h-index" $ do
      hIndexes <- either (fail . show) pure . parseHIndexes =<< LBS.readFile "test/fixtures/openalex-authors.json"
      hIndexes `shouldMatchList` [("A5036790226", 53), ("A5036860076", 45), ("A5051808238", 3)]

  describe "refsFor" $ do
    let ids arxiv acl = PaperIds {arxivId = arxiv >>= parseArxivId, aclId = acl >>= parseAclId, corpusId = Nothing}

    it "asks for arXiv papers by their arXiv DOI and matches the answer by the arXiv id" $
      refsFor (ids (Just "2303.05392") Nothing) Nothing `shouldBe` Just ("10.48550/arxiv.2303.05392", ["arxiv:2303.05392"])

    it "asks for other papers by their DOI and matches by DOI or Anthology id" $
      refsFor (ids Nothing (Just "2023.eacl-demo.27")) (Just "10.18653/v1/2023.eacl-demo.27")
        `shouldBe` Just ("10.18653/v1/2023.eacl-demo.27", ["doi:10.18653/v1/2023.eacl-demo.27", "acl:2023.eacl-demo.27"])

    it "can't ask for papers without arXiv id or DOI, or with a DOI the filter syntax would split" $
      map (uncurry refsFor) [(ids Nothing (Just "P19-1001"), Nothing), (ids Nothing Nothing, Just "10.1000/a,b")] `shouldBe` [Nothing, Nothing]
