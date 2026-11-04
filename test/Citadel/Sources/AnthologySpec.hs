module Citadel.Sources.AnthologySpec (spec) where

import Citadel.Domain.AclId (aclIdText)
import Citadel.Domain.Paper (AnthologyPaper (..), DatePrecision (..))
import Citadel.Sources.Anthology (parseBibTeX)
import Data.Maybe (catMaybes)
import Data.Text qualified as Text
import Data.Text.Lazy.IO qualified as Lazy.Text
import Data.Time (fromGregorian)
import Test.Hspec

spec :: Spec
spec = describe "parseBibTeX" $ do
  it "reads papers and articles but skips volumes" $ do
    papers <- catMaybes . parseBibTeX <$> Lazy.Text.readFile "test/fixtures/anthology.bib"
    map (aclIdText . (.aclId)) papers
      `shouldBe` ["2026.wslp-1.1", "2026.dnd-17.1", "2026.trustnlp-main.4", "2024.stil-1.1", "2026.surgellm-1.17"]

  it "reads the DOI in lower case" $ do
    papers <- catMaybes . parseBibTeX <$> Lazy.Text.readFile "test/fixtures/anthology.bib"
    map (.doi) (take 3 papers) `shouldBe` [Just "10.18653/2026.wslp-1.1", Just "10.5210/dad.2026.101", Just "10.18653/v1/2026.trustnlp-main.4"]

  it "converts names and titles from LaTeX and keeps the date precision" $ do
    papers <- catMaybes . parseBibTeX <$> Lazy.Text.readFile "test/fixtures/anthology.bib"
    let paper i = [p | p <- papers, aclIdText p.aclId == i]
    map (take 1 . drop 5 . (.authors)) (paper "2026.wslp-1.1") `shouldBe` [["Tomáš Železný"]]
    map (\p -> (p.publishedOn, p.precision)) (paper "2026.wslp-1.1") `shouldBe` [(fromGregorian 2026 10 1, MonthPrecision)]
    map (\p -> (p.title, p.publishedOn, p.precision, p.abstract)) (paper "2024.stil-1.1")
      `shouldBe` [("A Linguagem em Foco: Anotação de Sinalizadores Discursivos em Textos Jornalísticos", fromGregorian 2024 1 1, YearPrecision, Nothing)]

  it "keeps each paper's entry as written, with its key but without the abstract" $ do
    papers <- catMaybes . parseBibTeX <$> Lazy.Text.readFile "test/fixtures/anthology.bib"
    let entry = mconcat [p.bibtex | p <- papers, aclIdText p.aclId == "2026.wslp-1.1"]
    Text.takeWhile (/= '\n') entry `shouldBe` "@inproceedings{singh-etal-2026-second,"
    entry `shouldSatisfy` Text.isInfixOf "    title = \"Second Workshop on Sign Language Processing ({WSLP}-2026)\""
    entry `shouldSatisfy` Text.isInfixOf "    month = oct"
    entry `shouldNotSatisfy` Text.isInfixOf "abstract"
    Text.takeEnd 2 entry `shouldBe` "\n}"
