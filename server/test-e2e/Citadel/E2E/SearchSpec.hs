module Citadel.E2E.SearchSpec (spec) where

import Citadel.E2E.Harness
import Citadel.E2E.Upstream (embeddingAlong)
import Citadel.Pipeline.Pdfs (extractTexts)
import Data.ByteString.Lazy qualified as LBS
import Data.Foldable (for_)
import Data.Text (Text)
import Data.Time (fromGregorian)
import Test.Hspec

spec :: Spec
spec = around withCitadel $ describe "search" $ do
  it "finds papers by meaning: those closest to the query's vector" $ \c -> do
    let day = fromGregorian 2026 3 1
        along text = embeddingAlong [(sum (map fromEnum text) `mod` 768, 1)]
    _ <- insertPaper c (fixture "Marsupial language models" day) {embedding = Just (along "quokka")}
    _ <- insertPaper c (fixture "Unrelated parsing paper" day) {embedding = Just (along "zzz")}
    _ <- insertPaper c (fixture "Paper without a vector" day)
    found <- get c alice "/api/papers?q=quokka&match=meaning&sort=text"
    found `shouldSatisfy` appearsBefore "Marsupial language models" "Unrelated parsing paper"
    found `shouldNotSatisfy` has "Paper without a vector"
    get c alice "/api/papers?q=quokka" >>= (`shouldNotSatisfy` has "Marsupial language models")

  it "finds the closest papers among those a list shows, like a library's" $ \c -> do
    let day = fromGregorian 2026 3 1
        quokka = sum (map fromEnum ("quokka" :: String)) `mod` 768
    for_ [1 .. 200 :: Int] $ \n -> insertPaper c (fixture ("Decoy " <> showText n) day) {embedding = Just (embeddingAlong [(quokka, 1)])}
    kept <- insertPaper c (fixture "Kept paper" day) {embedding = Just (embeddingAlong [(quokka, 0.8), (0, 0.2)])}
    _ <- sendJson c alice "PUT" ("/api/papers/" <> showText kept <> "/status") "{\"status\":\"toRead\"}"
    get c alice "/api/papers?q=quokka&match=meaning" >>= (`shouldNotSatisfy` has "Kept paper")
    get c alice "/api/papers?q=quokka&match=meaning&shelf=library" >>= (`shouldSatisfy` has "Kept paper")

  it "finds library papers by the words of their PDFs, each user's own" $ \c -> do
    paperId <- insertPaper c (fixture "Plain title" (fromGregorian 2026 3 1))
    pdf <- LBS.readFile "test/fixtures/text.pdf"
    _ <- putBytes c alice ("/api/papers/" <> showText paperId <> "/pdf") pdf
    runApp' c extractTexts
    get c alice "/api/papers?q=wombat&match=fulltext" >>= (`shouldSatisfy` has "Plain title")
    get c alice "/api/papers?q=wombat" >>= (`shouldNotSatisfy` has "Plain title")
    get c bob "/api/papers?q=wombat&match=fulltext" >>= (`shouldNotSatisfy` has "Plain title")

alice, bob :: Maybe Text
alice = Just "alice"
bob = Just "bob"
