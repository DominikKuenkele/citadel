module Citadel.Sources.ArxivSpec (spec) where

import Citadel.Domain.ArxivId (arxivIdText)
import Citadel.Domain.Paper (ArxivPaper (..))
import Citadel.Sources.Arxiv (Page (..), authorNames, parsePage)
import Data.ByteString.Lazy qualified as LBS
import Data.Time (fromGregorian)
import Test.Hspec

spec :: Spec
spec = describe "parsePage" $ do
  it "reads records including pre-2007 IDs, the optional comment and the resumption token" $ do
    page <- either (fail . show) pure . parsePage =<< LBS.readFile "test/fixtures/oai-page.xml"
    map (\p -> (arxivIdText p.arxivId, p.publishedOn, p.comment)) page.papers
      `shouldBe` [ ("cmp-lg/9710001", fromGregorian 1997 10 10, Just "uses psfig, ipamacs"),
                   ("2610.37068", fromGregorian 2026 10 27, Just "14 pages, 2 figures, 10 tables, including references and appendices"),
                   ("2601.08892", fromGregorian 2026 1 13, Nothing),
                   ("2109.04867", fromGregorian 2021 9 10, Just "EMNLP 2021; code: https://github.com/whitammer/ibis")
                 ]
    page.changedUpTo `shouldBe` Just (fromGregorian 2026 11 6)
    page.resumptionToken `shouldSatisfy` (/= Nothing)

  it "takes the authors apart, without affiliations and with LaTeX decoded" $ do
    page <- either (fail . show) pure . parsePage =<< LBS.readFile "test/fixtures/oai-page.xml"
    map (.authors) (take 2 page.papers)
      `shouldBe` [ ["Evelyne Tzoukermann", "Dragomir R. Radev"],
                   ["Rong Huang", "Yi Xiong", "Yuan-Yuan Cheng", "Xiao-Ming Fu"]
                 ]
    authorNames "Raquel Fern\\'andez (UvA, Amsterdam), Ezgi Sar{\\i}kayak; and Keepace.ai Team"
      `shouldBe` ["Raquel Fernández", "Ezgi Sarıkayak", "Keepace.ai Team"]
    authorNames "John Smith, Jr., Jane Doe, et al." `shouldBe` ["John Smith Jr.", "Jane Doe"]

  it "treats an empty result as a last page without records" $ do
    page <- either (fail . show) pure . parsePage =<< LBS.readFile "test/fixtures/oai-empty.xml"
    page `shouldBe` Page {papers = [], unreadable = 0, changedUpTo = Nothing, resumptionToken = Nothing}
