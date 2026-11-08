module Citadel.E2E.UsersSpec (spec) where

import Citadel.E2E.Harness
import Citadel.Pipeline.AppTokens (hashed)
import Data.Text qualified as Text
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

  it "signs an app in through the browser, by a token of the device and never the proxy's headers, until it is revoked" $ \c -> do
    let login returnTo challenge = sendJson c (Just "alice") "POST" "/api/logins" (fields [("device", "Phone"), ("challenge", challenge), ("returnTo", returnTo)])
        exchange code verifier = sendJson c Nothing "POST" "/api/logins/token" (fields [("code", code), ("verifier", verifier)])
        field name response = Text.takeWhile (/= '"') (snd (Text.breakOnEnd ("\"" <> name <> "\":\"") response.body))
        codeIn response = snd (Text.breakOnEnd "code=" (field "redirect" response))
        expired = "This sign-in has expired; start again."

    login "https://evil.example/callback" (hashed "secret") >>= (`shouldSatisfy` has "\"outcome\":\"refused\"")
    (.status) <$> sendJson c Nothing "POST" "/api/logins" (fields [("device", "Phone"), ("challenge", "x"), ("returnTo", "citadel://login")]) `shouldReturn` 401

    -- A code works once, with the secret of the app that asked for it, and not for long.
    stolen <- login "citadel://login" (hashed "secret")
    exchange (codeIn stolen) "another secret" >>= (`shouldSatisfy` has expired)
    exchange (codeIn stolen) "secret" >>= (`shouldSatisfy` has expired)
    stale <- login "citadel://login" (hashed "secret")
    exec c "update app_logins set created_at = now() - interval '6 minutes'"
    exchange (codeIn stale) "secret" >>= (`shouldSatisfy` has expired)

    granted <- login "http://127.0.0.1:43210/callback" (hashed "secret")
    field "redirect" granted `shouldSatisfy` Text.isPrefixOf "http://127.0.0.1:43210/callback?code="
    issued <- exchange (codeIn granted) "secret"
    issued `shouldSatisfy` has "\"outcome\":\"issued\""
    let token = field "token" issued
    ((.body) <$> withToken c Nothing token "/api/me") `shouldReturn` "{\"name\":\"alice\"}"
    ((.body) <$> withToken c (Just "bob") token "/api/me") `shouldReturn` "{\"name\":\"alice\"}"
    (.status) <$> withToken c (Just "alice") "wrong" "/api/me" `shouldReturn` 401

    get c (Just "alice") "/api/tokens" >>= (`shouldSatisfy` has "\"name\":\"Phone\"")
    queryText c ("select count(*)::text from app_tokens where hash like '%' || " <> lit token <> " || '%'") `shouldReturn` "0"

    -- Signing the same device in again leaves one entry, and only the newest token works.
    again <- login "citadel://login" (hashed "secret")
    token2 <- field "token" <$> exchange (codeIn again) "secret"
    queryText c "select count(*)::text from app_tokens" `shouldReturn` "1"
    (.status) <$> withToken c Nothing token "/api/me" `shouldReturn` 401
    (.status) <$> withToken c Nothing token2 "/api/me" `shouldReturn` 200
    -- Using it shows when the device was last seen.
    get c (Just "alice") "/api/tokens" >>= (`shouldSatisfy` has "\"lastSeenAt\"")

    tokenId <- queryText c "select id::text from app_tokens"
    _ <- sendJson c (Just "bob") "DELETE" ("/api/tokens/" <> tokenId) ""
    (.status) <$> withToken c Nothing token2 "/api/me" `shouldReturn` 200
    _ <- sendJson c (Just "alice") "DELETE" ("/api/tokens/" <> tokenId) ""
    (.status) <$> withToken c Nothing token2 "/api/me" `shouldReturn` 401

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
    get c (Just "bob") "/api/papers?starred" >>= (`shouldSatisfy` has "Shared paper")
    get c (Just "alice") "/api/papers?starred" >>= (`shouldNotSatisfy` has "Shared paper")
