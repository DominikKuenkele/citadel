module Citadel.E2E.SettingsSpec (spec) where

import Citadel.E2E.Harness
import Data.Aeson (encode, object, (.=))
import Data.ByteString.Lazy qualified as LBS
import Data.Text (Text)
import Data.Time (fromGregorian)
import Test.Hspec

spec :: Spec
spec = around withCitadel $ describe "settings" $ do
  it "ranks with each user's own weights" $ \c -> do
    _ <- insertPaper c (fixture "Old classic" (fromGregorian 2000 1 1)) {citations = 5000}
    _ <- insertPaper c (fixture "New preprint" (fromGregorian 2026 10 1))
    _ <- sendJson c alice "PUT" "/api/settings/weights" (weights 0 1 0 0 0)
    _ <- sendJson c bob "PUT" "/api/settings/weights" (weights 0 0 1 0 0)
    get c alice "/api/papers" >>= (`shouldSatisfy` appearsBefore "New preprint" "Old classic")
    get c bob "/api/papers" >>= (`shouldSatisfy` appearsBefore "Old classic" "New preprint")
    ((.body) <$> get c alice "/api/settings/weights") `shouldReturn` "{\"topic\":0.0,\"recency\":1.0,\"citations\":0.0,\"authors\":0.0,\"venue\":0.0}"

  it "rates a venue by the tier set for it, and by the default again once reset" $ \c -> do
    _ <- insertPaper c (fixture "Biomedical paper" (fromGregorian 2026 3 1)) {aclId = Just "2024.bionlp-1.1"}
    let badge = get c alice "/api/papers?q=biomedical"
    badge >>= (`shouldSatisfy` has "\"tier\":\"workshop\"")
    rated <- sendJson c alice "PUT" "/api/settings/tiers" (fields [("venue", "bionlp"), ("tier", "tier1")])
    rated `shouldSatisfy` has "\"venue\":\"bionlp\""
    rated `shouldSatisfy` has "\"defaultTier\":\"workshop\""
    badge >>= (`shouldSatisfy` has "\"tier\":\"tier1\"")
    _ <- sendJson c alice "PUT" "/api/settings/tiers" (fields [("venue", "bionlp")])
    badge >>= (`shouldSatisfy` has "\"tier\":\"workshop\"")

  it "adds a venue by name for harvesting and excludes it again" $ \c -> do
    let venue path name = sendJson c alice "POST" ("/api/settings/venues" <> path) (fields [("name", name)])
    venue "" "Interspeech" >>= (`shouldSatisfy` has "Added Interspeech (1147 papers in Semantic Scholar).")
    queryText c "select name || ' ' || query from venues" `shouldReturn` "Interspeech Interspeech"
    _ <- venue "/exclude" "Interspeech"
    queryText c "select count(*)::text from venues" `shouldReturn` "0"
    venue "" "Nonexistent Conference" >>= (`shouldSatisfy` has "Semantic Scholar has no papers for")
  where
    weights :: Double -> Double -> Double -> Double -> Double -> LBS.ByteString
    weights topic recency citations authors venue = encode (object ["topic" .= topic, "recency" .= recency, "citations" .= citations, "authors" .= authors, "venue" .= venue])

alice, bob :: Maybe Text
alice = Just "alice"
bob = Just "bob"
