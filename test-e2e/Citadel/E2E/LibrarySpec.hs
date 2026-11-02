module Citadel.E2E.LibrarySpec (spec) where

import Citadel.E2E.Harness
import Data.Time (fromGregorian)
import Test.Hspec

spec :: Spec
spec = around withCitadel $
  describe "the library" $
    it "keeps papers to read and starred papers apart" $ \c -> do
      toRead <- insertPaper c (fixture "Paper to read" day)
      keeper <- insertPaper c (fixture "Paper to keep" day)
      _ <- post c alice ("/library/to-read/" <> showText toRead) []
      _ <- post c alice ("/library/starred/" <> showText keeper) []

      toReadTab <- get c alice "/library/to-read"
      toReadTab `shouldSatisfy` has "Paper to read"
      toReadTab `shouldNotSatisfy` has "Paper to keep"
      starredTab <- get c alice "/library/starred"
      starredTab `shouldSatisfy` has "Paper to keep"
      starredTab `shouldNotSatisfy` has "Paper to read"

      _ <- delete c alice ("/library/to-read/" <> showText toRead)
      _ <- post c alice ("/library/starred/" <> showText toRead) []
      get c alice "/library/to-read" >>= (`shouldNotSatisfy` has "Paper to read")
      get c alice "/library/starred" >>= (`shouldSatisfy` has "Paper to read")
  where
    alice = Just "alice"
    day = fromGregorian 2026 3 1
