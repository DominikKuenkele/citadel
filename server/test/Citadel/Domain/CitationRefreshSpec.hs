module Citadel.Domain.CitationRefreshSpec (spec) where

import Citadel.Domain.CitationRefresh (batchDue)
import Data.Time (UTCTime (..), addUTCTime, fromGregorian, nominalDay)
import Test.Hspec

spec :: Spec
spec = do
  let now = UTCTime (fromGregorian 2026 11 15) 0
      ago minutes = addUTCTime (-60 * minutes) now
      daysAgo days = addUTCTime (-days * nominalDay) now
      weekOld n = replicate n (daysAgo 7.5)

  it "spaces full batches by their share of the week, a little less so a backlog drains" $ do
    -- 214,000 papers in batches of 500: one every 0.9 × 10,080 min × 500 / 214,000 ≈ 21 min.
    batchDue 500 now 214000 (Just (ago 20)) (weekOld 500) `shouldBe` False
    batchDue 500 now 214000 (Just (ago 22)) (weekOld 500) `shouldBe` True
    batchDue 500 now 428000 (Just (ago 11)) (weekOld 500) `shouldBe` True

  it "waits for a full batch until one of its papers is a day overdue" $ do
    batchDue 500 now 214000 Nothing (weekOld 499) `shouldBe` False
    batchDue 500 now 214000 Nothing (daysAgo 8.5 : weekOld 10) `shouldBe` True

  it "refreshes a library too small to fill a batch at most weekly" $ do
    batchDue 500 now 11 (Just (daysAgo 6)) [daysAgo 9] `shouldBe` False
    batchDue 500 now 11 (Just (daysAgo 6.5)) [daysAgo 9] `shouldBe` True

  it "sends nothing when nothing is due" $
    batchDue 500 now 0 Nothing [] `shouldBe` False
