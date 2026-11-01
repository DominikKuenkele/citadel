module Citadel.Sources.ArxivSpec (spec) where

import Citadel.Domain.ArxivId (arxivIdText)
import Citadel.Domain.Paper (ArxivPaper (..))
import Citadel.Sources.Arxiv (Announcement (..), parseEntries, parseFeed)
import Data.ByteString.Lazy qualified as LBS
import Data.Time (fromGregorian)
import Test.Hspec

spec :: Spec
spec = do
  describe "parseFeed" $
    it "keeps new submissions and cross-lists, not replacements" $ do
      feed <- LBS.readFile "test/fixtures/arxiv-feed.atom"
      fmap (map (\a -> (arxivIdText a.arxivId, a.announcedOn))) (parseFeed feed)
        `shouldBe` Right [("2603.05522", fromGregorian 2026 3 9), ("2603.03668", fromGregorian 2026 3 9)]

  describe "parseEntries" $
    it "reads metadata including the optional comment" $ do
      papers <- either (fail . show) pure . parseEntries =<< LBS.readFile "test/fixtures/arxiv-api.xml"
      map (\p -> (arxivIdText p.arxivId, p.comment, p.publishedOn, length p.authors)) papers
        `shouldBe` [ ("2605.19196", Nothing, fromGregorian 2026 5 18, 8),
                     ("2605.19220", Just "Accepted by ICML 2026 Position Paper Track", fromGregorian 2026 5 19, 4)
                   ]
