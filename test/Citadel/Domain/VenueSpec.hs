module Citadel.Domain.VenueSpec (spec) where

import Citadel.Domain.AclId (parseAclId)
import Citadel.Domain.Venue (Alias (..), Cooccurrence (..), learnAliases, venueKey)
import Data.Map.Strict qualified as Map
import Test.Hspec

spec :: Spec
spec = do
  describe "venueKey" $ do
    it "names the venue of new Anthology ids by their volume" $
      map (\a -> venueKey mempty (parseAclId a) Nothing Nothing Nothing) ["2026.acl-long.12", "2024.acl-short.3", "2026.findings-emnlp.3", "2026.wslp-1.1"]
        `shouldBe` map Just ["acl", "acl", "findings", "wslp"]

    it "names the venue of old Anthology ids by their first letter" $
      map (\a -> venueKey mempty (parseAclId a) Nothing Nothing Nothing) ["P19-1001", "D07-1001", "W19-1001", "Z99-1001"]
        `shouldBe` map Just ["acl", "emnlp", "ws", "z"]

    it "prefers the Anthology id, then Semantic Scholar's venue name, then OpenAlex's" $
      [ venueKey mempty (parseAclId "P19-1001") (Just "S2 name") (Just "S1") (Just "OA name"),
        venueKey mempty Nothing (Just "S2 name") (Just "S1") (Just "OA name"),
        venueKey mempty Nothing Nothing (Just "S1") (Just "OA name"),
        venueKey mempty Nothing Nothing Nothing Nothing
      ]
        `shouldBe` [Just "acl", Just "S2 name", Just "OA name", Nothing]

    it "follows the aliases of the source venues, an OpenAlex source also through Semantic Scholar's name" $ do
      let aliases = Map.fromList [(("s2", "Annual Meeting of the ACL"), "acl"), (("openalex", "S1"), "Interspeech"), (("openalex", "S2"), "Some Workshop"), (("s2", "Some Workshop"), "ws")]
      [ venueKey aliases Nothing (Just "Annual Meeting of the ACL") (Just "S1") Nothing,
        venueKey aliases Nothing Nothing (Just "S1") (Just "OA name"),
        venueKey aliases Nothing Nothing (Just "S2") (Just "OA name")
        ]
        `shouldBe` [Just "acl", Just "Interspeech", Just "ws"]

  describe "learnAliases" $ do
    let seen source sourceId venue papers = Cooccurrence {source, sourceId, venue, papers}
        learned = map (\a -> (a.source, a.sourceId, a.venue)) . learnAliases

    it "maps a source's venue to the venue most of its papers have, despite a few co-located workshops" $
      learned [seen "s2" "v-acl" "acl" 64, seen "s2" "v-acl" "ws" 3] `shouldBe` [("s2", "v-acl", "acl")]

    it "leaves a source's venue unmapped when too few papers or too small a share agree" $
      learned [seen "s2" "few" "acl" 4, seen "s2" "split" "acl" 10, seen "s2" "split" "emnlp" 5] `shouldBe` []

    it "learns each source's venues on their own" $
      learned [seen "s2" "x" "emnlp" 6, seen "openalex" "x" "naacl" 6] `shouldBe` [("openalex", "x", "naacl"), ("s2", "x", "emnlp")]
