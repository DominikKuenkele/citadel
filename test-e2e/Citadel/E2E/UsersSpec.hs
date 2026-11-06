module Citadel.E2E.UsersSpec (spec) where

import Citadel.E2E.Harness
import Data.Time (fromGregorian)
import Test.Hspec

spec :: Spec
spec = around withCitadel $ describe "users" $ do
  it "turns away API requests nobody signed in for, but still serves the client's files" $ \c -> do
    (.status) <$> get c Nothing "/api/papers" `shouldReturn` 401
    (.status) <$> sendJson c Nothing "POST" "/api/topics" (fields [("name", "Sneaky")]) `shouldReturn` 401
    (.status) <$> get c Nothing "/api/status" `shouldReturn` 401
    (.status) <$> sendJson c Nothing "POST" "/api/settings/venues" (fields [("name", "ICASSP")]) `shouldReturn` 401
    (.status) <$> get c Nothing "/robots.txt" `shouldReturn` 200

  it "shows who is signed in" $ \c -> do
    ((.body) <$> get c (Just "alice") "/api/me") `shouldReturn` "{\"name\":\"alice\"}"
    (.status) <$> get c Nothing "/api/me" `shouldReturn` 401

  it "serves the client app, which routes any of its paths itself" $ \c -> do
    get c (Just "alice") "/" >>= (`shouldSatisfy` has "<title>Citadel client</title>")
    get c (Just "alice") "/library/starred" >>= (`shouldSatisfy` has "<title>Citadel client</title>")
    ((.body) <$> get c (Just "alice") "/robots.txt") `shouldReturn` "User-agent: *"

  it "hands the data from before there were users to the first user who signs in" $ \c -> do
    exec c "insert into users (subject) values (null); insert into topics (user_id, name) values (1, 'From before')"
    get c (Just "alice") "/api/topics" >>= (`shouldSatisfy` has "From before")
    get c (Just "bob") "/api/topics" >>= (`shouldNotSatisfy` has "From before")

  it "keeps each user's topics, seeds and library to themselves" $ \c -> do
    paperId <- insertPaper c (fixture "Shared paper" (fromGregorian 2026 1 1))
    topicId <- newTopic c (Just "alice") "Alice topic"
    let seedUrl = "/api/topics/" <> topicId <> "/papers/" <> showText paperId <> "/seed"

    sendJson c (Just "bob") "PUT" seedUrl "{\"polarity\":\"positive\"}" >>= (`shouldSatisfy` has "\"outcome\":\"refused\"")
    queryText c "select count(*)::text from topic_seeds" `shouldReturn` "0"
    get c (Just "bob") "/api/topics" >>= (`shouldNotSatisfy` has "Alice topic")

    _ <- sendJson c (Just "bob") "PUT" ("/api/papers/" <> showText paperId <> "/star") "{\"starred\":true}"
    get c (Just "bob") "/api/papers?shelf=starred" >>= (`shouldSatisfy` has "Shared paper")
    get c (Just "alice") "/api/papers?shelf=starred" >>= (`shouldNotSatisfy` has "Shared paper")
