module Citadel.E2E.ApiSpec (spec) where

import Citadel.E2E.Harness
import Data.Time (fromGregorian)
import Test.Hspec

spec :: Spec
spec = around withCitadel $
  describe "the JSON API" $
    it "lists papers by the list's filters and changes what the user did with them" $ \c -> do
      paper <- insertPaper c (fixture "Parsing with Grammars" day) {s2Venue = Just "Interspeech"}
      _ <- insertPaper c (fixture "Elsewhere" day)
      listed <- get c alice "/api/papers?venue=interspeech&sort=recency&dir=asc"
      listed `shouldSatisfy` has "\"total\":1"
      listed `shouldSatisfy` has "\"title\":\"Parsing with Grammars\""
      listed `shouldNotSatisfy` has "null"

      let url action = "/api/papers/" <> showText paper <> action
      starred <- sendJson c alice "PUT" (url "/star") "{\"starred\":true}"
      starred.body `shouldBe` "{\"entry\":{\"starred\":true,\"groups\":[],\"hasPdf\":false}}"

      _ <- post c alice "/library/groups" [("name", "Thesis"), ("parent", "")]
      thesis <- queryText c "select id::text from library_groups"
      joined <- sendJson c alice "PUT" (url ("/groups/" <> thesis)) ""
      joined `shouldSatisfy` has ("\"outcome\":\"changed\"")
      joined `shouldSatisfy` has ("\"groups\":[" <> thesis <> "]")
      ((.body) <$> sendJson c (Just "bob") "PUT" (url ("/groups/" <> thesis)) "")
        `shouldReturn` "{\"outcome\":\"refused\",\"reason\":\"There is no such group.\"}"

      ((.body) <$> sendJson c alice "POST" (url "/pdf/import") "")
        `shouldReturn` "{\"outcome\":\"refused\",\"reason\":\"Neither the Anthology nor arXiv has this paper, so there is no PDF to import; upload one instead.\"}"

      _ <- sendJson c alice "DELETE" (url ("/groups/" <> thesis)) ""
      ((.body) <$> sendJson c alice "PUT" (url "/star") "{\"starred\":false}") `shouldReturn` "{}"
  where
    alice = Just "alice"
    day = fromGregorian 2026 3 1
