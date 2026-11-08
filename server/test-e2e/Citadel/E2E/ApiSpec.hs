module Citadel.E2E.ApiSpec (spec) where

import Citadel.E2E.Harness
import Control.Concurrent (forkIO)
import Control.Concurrent.MVar (newEmptyMVar, putMVar, takeMVar)
import Data.Time (fromGregorian)
import Test.Hspec

spec :: Spec
spec = changed >> importedAtOnce >> watched

changed :: Spec
changed = around withCitadel $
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
      starred.body `shouldBe` "{\"outcome\":\"changed\",\"entry\":{\"starred\":true,\"groups\":[],\"hasPdf\":false}}"

      _ <- sendJson c alice "POST" "/api/groups" "{\"name\":\"Thesis\"}"
      thesis <- queryText c "select id::text from library_groups"
      joined <- sendJson c alice "PUT" (url ("/groups/" <> thesis)) ""
      joined `shouldSatisfy` has ("\"outcome\":\"changed\"")
      joined `shouldSatisfy` has ("\"groups\":[" <> thesis <> "]")
      ((.body) <$> sendJson c (Just "bob") "PUT" (url ("/groups/" <> thesis)) "")
        `shouldReturn` "{\"outcome\":\"refused\",\"reason\":\"There is no such group.\"}"

      ((.body) <$> sendJson c alice "POST" (url "/pdf/import") "")
        `shouldReturn` "{\"outcome\":\"refused\",\"reason\":\"Neither the Anthology nor arXiv has this paper, so there is no PDF to import; upload one instead.\"}"

      _ <- sendJson c alice "DELETE" (url ("/groups/" <> thesis)) ""
      ((.body) <$> sendJson c alice "PUT" (url "/star") "{\"starred\":false}") `shouldReturn` "{\"outcome\":\"left\"}"
  where
    alice = Just "alice"
    day = fromGregorian 2026 3 1

importedAtOnce :: Spec
importedAtOnce = around withCitadel $
  it "imports the same entry twice at once, and the key goes to one of the papers" $ \c -> do
    let entry = "{\"bibtex\":\"@misc{notes1999, title = {Handwritten Notes}, year = 1999}\"}"
    done <- newEmptyMVar
    _ <- forkIO (sendJson c alice "POST" "/api/import" entry >>= putMVar done)
    second <- sendJson c alice "POST" "/api/import" entry
    first <- takeMVar done
    map (.status) [first, second] `shouldBe` [200, 200]
    queryText c "select string_agg(key, ' ') from citation_keys" `shouldReturn` "notes1999"
    -- A failed statement must not leave its connection unusable for the next requests.
    statuses <- traverse (const ((.status) <$> get c alice "/api/papers?shelf=library")) [1 .. 12 :: Int]
    statuses `shouldSatisfy` all (== 200)
  where
    alice = Just "alice"

watched :: Spec
watched = around withCitadel $
  describe "what watches the server" $
    it "gets its health without signing in, and errors only from signed-in clients" $ \c -> do
      health <- get c Nothing "/api/health"
      health.body `shouldBe` "{\"database\":\"ok\"}"
      let report = "{\"message\":\"TypeError: x\",\"page\":\"/library\",\"platform\":\"web\"}"
      (.status) <$> sendJson c Nothing "POST" "/api/client-errors" report `shouldReturn` 401
      (.status) <$> sendJson c (Just "alice") "POST" "/api/client-errors" report `shouldReturn` 204
