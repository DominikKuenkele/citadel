module Citadel.Domain.VenueSpec (spec) where

import Citadel.Domain.AclId (parseAclId)
import Citadel.Domain.Venue (Alias (..), Cooccurrence (..), learnAliases, venueKey)
import Data.Map.Strict qualified as Map
import Test.Hspec

spec :: Spec
spec = do
  describe "venueKey" $ do
    it "names the venue of new Anthology ids by their volume" $
      map (\a -> venueKey mempty (parseAclId a) Nothing Nothing Nothing Nothing) ["2026.acl-long.12", "2024.acl-short.3", "2026.findings-emnlp.3", "2026.wslp-1.1"]
        `shouldBe` map Just ["acl", "acl", "findings", "wslp"]

    it "names the venue of old Anthology ids by their first letter" $
      map (\a -> venueKey mempty (parseAclId a) Nothing Nothing Nothing Nothing) ["P19-1001", "D07-1001", "W19-1001", "Z99-1001"]
        `shouldBe` map Just ["acl", "emnlp", "ws", "z"]

    it "rates a main conference's other tracks and its workshops apart, by the proceedings' title" $
      [ venueKey mempty (parseAclId a) (Just title) Nothing Nothing Nothing
      | (a, title) <-
          [ ("2023.acl-long.1", "Proceedings of the 61st Annual Meeting of the Association for Computational Linguistics (Volume 1: Long Papers)"),
            -- A new id names its track, whatever the title says.
            ("2023.acl-srw.1", "Annual Meeting of the Association for Computational Linguistics"),
            ("P18-4001", "Proceedings of ACL 2018, System Demonstrations"),
            ("D18-2001", "Proceedings of the 2018 Conference on Empirical Methods in Natural Language Processing: Tutorial Abstracts"),
            ("2024.naacl-industry.1", "North American Chapter of the Association for Computational Linguistics"),
            ("D19-5801", "Proceedings of the 2nd Workshop on Machine Reading for Question Answering"),
            ("S16-1001", "Proceedings of the 10th International Workshop on Semantic Evaluation (SemEval-2016)")
          ]
      ]
        `shouldBe` map Just ["acl", "acl-srw", "acl-demos", "emnlp-tutorials", "naacl-industry", "ws", "semeval"]

    it "prefers the Anthology id, then Semantic Scholar's venue name, then OpenAlex's" $
      [ venueKey mempty (parseAclId "P19-1001") Nothing (Just "S2 name") (Just "S1") (Just "OA name"),
        venueKey mempty Nothing Nothing (Just "S2 name") (Just "S1") (Just "OA name"),
        venueKey mempty Nothing Nothing Nothing (Just "S1") (Just "OA name"),
        venueKey mempty Nothing Nothing Nothing Nothing Nothing
      ]
        `shouldBe` [Just "acl", Just "S2 name", Just "OA name", Nothing]

    it "follows the aliases of the source venues, an OpenAlex source also through Semantic Scholar's name" $ do
      let aliases = Map.fromList [(("s2", "Annual Meeting of the ACL"), "acl"), (("openalex", "S1"), "Interspeech"), (("openalex", "S2"), "Some Workshop"), (("s2", "Some Workshop"), "ws")]
      [ venueKey aliases Nothing Nothing (Just "Annual Meeting of the ACL") (Just "S1") Nothing,
        venueKey aliases Nothing Nothing Nothing (Just "S1") (Just "OA name"),
        venueKey aliases Nothing Nothing Nothing (Just "S2") (Just "OA name")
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
