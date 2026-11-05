module Citadel.E2E.UsersSpec (spec) where

import Citadel.E2E.Harness
import Data.Time (fromGregorian)
import Test.Hspec

spec :: Spec
spec = around withCitadel $ describe "users" $ do
  it "turns away requests nobody signed in for, but still serves static files" $ \c -> do
    (.status) <$> get c Nothing "/" `shouldReturn` 401
    (.status) <$> post c Nothing "/topics" [("name", "Sneaky")] `shouldReturn` 401
    (.status) <$> get c Nothing "/status" `shouldReturn` 401
    (.status) <$> get c Nothing "/static/logo.png" `shouldReturn` 200

  it "shows who is signed in" $ \c -> do
    get c (Just "alice") "/library" >>= (`shouldSatisfy` has ">alice</span>")
    ((.body) <$> get c (Just "alice") "/api/me") `shouldReturn` "{\"name\":\"alice\"}"
    (.status) <$> get c Nothing "/api/me" `shouldReturn` 401

  it "serves the client app, which routes any of its paths itself" $ \c -> do
    get c (Just "alice") "/app/library/groups" >>= (`shouldSatisfy` has "<title>Citadel client</title>")
    ((.body) <$> get c (Just "alice") "/app/robots.txt") `shouldReturn` "User-agent: *"

  it "hands the data from before there were users to the first user who signs in" $ \c -> do
    exec c "insert into users (subject) values (null); insert into topics (user_id, name) values (1, 'From before')"
    get c (Just "alice") "/topics" >>= (`shouldSatisfy` has "From before")
    get c (Just "bob") "/topics" >>= (`shouldNotSatisfy` has "From before")

  it "keeps each user's topics, seeds and library to themselves" $ \c -> do
    paperId <- insertPaper c (fixture "Shared paper" (fromGregorian 2026 1 1))
    _ <- post c (Just "alice") "/topics" [("name", "Alice topic")]
    topicId <- queryText c "select id::text from topics"
    let seedUrl = "/topics/" <> topicId <> "/papers/" <> showText paperId <> "/more"

    _ <- post c (Just "bob") seedUrl []
    _ <- post c (Just "bob") ("/papers/" <> showText paperId <> "/seed") [("topic", topicId)]
    queryText c "select count(*)::text from topic_seeds" `shouldReturn` "0"
    get c (Just "bob") "/topics" >>= (`shouldNotSatisfy` has "Alice topic")

    _ <- post c (Just "bob") ("/papers/" <> showText paperId <> "/star") [("starred", "true")]
    get c (Just "bob") "/library/starred" >>= (`shouldSatisfy` has "Shared paper")
    get c (Just "alice") "/library/starred" >>= (`shouldNotSatisfy` has "Shared paper")
