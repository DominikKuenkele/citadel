module Citadel.E2E.SettingsSpec (spec) where

import Citadel.E2E.Harness
import Data.Text (Text)
import Data.Time (fromGregorian)
import Test.Hspec

spec :: Spec
spec = around withCitadel $ describe "settings" $ do
  it "ranks with each user's own weights" $ \c -> do
    _ <- insertPaper c (fixture "Old classic" (fromGregorian 2000 1 1)) {citations = 5000}
    _ <- insertPaper c (fixture "New preprint" (fromGregorian 2026 10 1))
    _ <- post c alice "/settings" (weights "0" "1" "0" "0" "0")
    _ <- post c bob "/settings" (weights "0" "0" "1" "0" "0")
    get c alice "/?days=" >>= (`shouldSatisfy` appearsBefore "New preprint" "Old classic")
    get c bob "/?days=" >>= (`shouldSatisfy` appearsBefore "Old classic" "New preprint")
    get c alice "/settings" >>= (`shouldSatisfy` has "name=\"recency\" min=\"0\" max=\"1\" step=\"0.01\" value=\"1.00\"")

  it "rates a venue by the tier set for it, and by the default again once reset" $ \c -> do
    _ <- insertPaper c (fixture "Biomedical paper" (fromGregorian 2026 3 1)) {aclId = Just "2024.bionlp-1.1"}
    let badge = get c alice "/?days=&q=biomedical"
    badge >>= (`shouldSatisfy` has ">Workshop</span>")
    _ <- post c alice "/settings/tiers" [("venue", "bionlp"), ("tier", "tier1")]
    badge >>= (`shouldSatisfy` has ">Tier 1</span>")
    _ <- post c alice "/settings/tiers" [("venue", "bionlp"), ("tier", "")]
    badge >>= (`shouldSatisfy` has ">Workshop</span>")

  it "adds a venue by name for harvesting and excludes it again" $ \c -> do
    post c alice "/settings/venues/add" [("name", "Interspeech")] >>= (`shouldSatisfy` has "Added Interspeech (1147 papers in Semantic Scholar).")
    queryText c "select name || ' ' || query from venues" `shouldReturn` "Interspeech Interspeech"
    _ <- post c alice "/settings/venues/exclude" [("name", "Interspeech")]
    queryText c "select count(*)::text from venues" `shouldReturn` "0"
    post c alice "/settings/venues/add" [("name", "Nonexistent Conference")] >>= (`shouldSatisfy` has "Semantic Scholar has no papers for")
  where
    weights topic recency citations authors venue = [("topic", topic), ("recency", recency), ("citations", citations), ("authors", authors), ("venue", venue)]

alice, bob :: Maybe Text
alice = Just "alice"
bob = Just "bob"
