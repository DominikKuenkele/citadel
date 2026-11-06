module Citadel.E2E.VenuesSpec (spec) where

import Citadel.E2E.Harness
import Citadel.Pipeline.Venues (learnVenueAliases)
import Control.Monad (forM_)
import Data.Text (Text)
import Data.Time (fromGregorian)
import Test.Hspec

spec :: Spec
spec = around withCitadel $
  describe "venue aliases" $ do
    it "learns which Anthology venue a source's venue stands for and rates its other papers by it" $ \c -> do
      forM_ [1 .. 6 :: Int] $ \i -> insertPaper c (fixture ("Paper " <> showText i) day) {aclId = Just ("2024.acl-long." <> showText i), s2Venue = Just "Annual Meeting of the ACL"}
      outside <- insertPaper c (fixture "Not in the Anthology" day) {s2Venue = Just "Annual Meeting of the ACL"}
      runApp' c learnVenueAliases
      queryText c "select source || ' ' || source_id || ' ' || venue || ' ' || papers from venue_aliases" `shouldReturn` "s2 Annual Meeting of the ACL acl 6"
      queryText c ("select venue_key from papers where id = " <> showText outside) `shouldReturn` "acl"
      table <- get c alice "/api/settings/tiers?q=acl"
      table `shouldSatisfy` has "\"source\":\"semanticScholar\",\"sourceId\":\"Annual Meeting of the ACL\""
      -- Anthology venues go by their id.
      table `shouldSatisfy` has "\"mergeable\":false"

    it "rates a venue by another one marked the same in Settings, until that is undone" $ \c -> do
      paper <- insertPaper c (fixture "At a renamed venue" day) {s2Venue = Just "Interspeech Conference"}
      -- Its venue comes from its OpenAlex source; arXiv.org must not become Interspeech.
      preprint <- insertPaper c (fixture "Also on arXiv" day) {s2Venue = Just "arXiv.org"}
      exec c ("insert into venue_aliases (source, source_id, venue, papers, share) values ('openalex', 'S1', 'Interspeech Conference', 6, 1); update papers set oa_source_id = 'S1', venue_key = 'Interspeech Conference' where id = " <> showText preprint)
      _ <- insertPaper c (fixture "At the venue" day) {s2Venue = Just "Interspeech"}
      let venueKeys = queryText c ("select string_agg(venue_key, ' ' order by id) from papers where id in (" <> showText paper <> ", " <> showText preprint <> ")")

      let merge target = sendJson c alice "POST" "/api/settings/tiers/merge" (fields [("venue", "Interspeech Conference"), ("target", target)])
      merge "Interspeec" >>= (`shouldSatisfy` has "There is no venue Interspeec.")
      _ <- merge "Interspeech"
      venueKeys `shouldReturn` "Interspeech Interspeech"
      queryText c "select string_agg(source || ':' || source_id, ' ' order by source, source_id) from venue_aliases where manual" `shouldReturn` "openalex:S1 s2:Interspeech Conference"

      table <- sendJson c alice "POST" "/api/settings/tiers/unmerge" (fields [("source", "semanticScholar"), ("sourceId", "Interspeech Conference")])
      queryText c ("select venue_key from papers where id = " <> showText paper) `shouldReturn` "Interspeech Conference"
      table `shouldSatisfy` has "Interspeech Conference"
  where
    day = fromGregorian 2024 6 1
    alice = Just ("alice" :: Text)
