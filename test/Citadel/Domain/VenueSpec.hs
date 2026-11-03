module Citadel.Domain.VenueSpec (spec) where

import Citadel.Domain.AclId (parseAclId)
import Citadel.Domain.Venue (venueKey)
import Test.Hspec

spec :: Spec
spec = describe "venueKey" $ do
  it "names the venue of new Anthology ids by their volume" $
    map (\a -> venueKey (parseAclId a) Nothing Nothing) ["2026.acl-long.12", "2024.acl-short.3", "2026.findings-emnlp.3", "2026.wslp-1.1"]
      `shouldBe` map Just ["acl", "acl", "findings", "wslp"]

  it "names the venue of old Anthology ids by their first letter" $
    map (\a -> venueKey (parseAclId a) Nothing Nothing) ["P19-1001", "D07-1001", "W19-1001", "Z99-1001"]
      `shouldBe` map Just ["acl", "emnlp", "ws", "z"]

  it "prefers the Anthology id, then Semantic Scholar's venue name, then OpenAlex's" $
    [venueKey (parseAclId "P19-1001") (Just "S2 name") (Just "OA name"), venueKey Nothing (Just "S2 name") (Just "OA name"), venueKey Nothing Nothing (Just "OA name"), venueKey Nothing Nothing Nothing]
      `shouldBe` [Just "acl", Just "S2 name", Just "OA name", Nothing]
