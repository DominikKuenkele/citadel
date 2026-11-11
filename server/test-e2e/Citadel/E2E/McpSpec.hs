module Citadel.E2E.McpSpec (spec) where

import Citadel.E2E.Harness
import Citadel.E2E.Upstream (embeddingAlong)
import Data.Aeson (Value (..), decode, encode, object, (.=))
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KeyMap
import Data.ByteString.Lazy qualified as LBS
import Data.Foldable (toList)
import Data.Maybe (fromMaybe, listToMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (encodeUtf8)
import Data.Time (fromGregorian)
import Test.Hspec

spec :: Spec
spec = around withCitadel $ describe "MCP" $ do
  it "lets an assistant with a token search papers and change settings as the user" $ \c -> do
    _ <- insertPaper c (fixture "Biomedical paper" (fromGregorian 2026 3 1)) {aclId = Just "2024.bionlp-1.1"}
    token <- textAt ["token"] <$> sendJson c alice "POST" "/api/tokens" (fields [("name", "Claude Code")])
    sendWithToken c token "POST" "/api/tokens" (fields [("name", "Another")]) >>= (`shouldSatisfy` has "Tokens are created in the browser.")
    sendWithToken c token "POST" "/api/logins" (fields [("device", "Laptop"), ("challenge", "abc"), ("returnTo", "citadel://login")])
      >>= (`shouldSatisfy` has "Apps are signed in from the browser.")
    let message content = sendWithToken c token "POST" "/api/mcp" (encode content)
        rpc :: Text -> Value -> IO Response
        rpc method params = message (object ["jsonrpc" .= ("2.0" :: Text), "id" .= (1 :: Int), "method" .= method, "params" .= params])
        tool :: Text -> Value -> IO Text
        tool name arguments = textOf <$> rpc "tools/call" (object ["name" .= name, "arguments" .= arguments])

    (.status) <$> sendJson c Nothing "POST" "/api/mcp" "{}" `shouldReturn` 401
    -- What clients that would listen for messages ask, which the server sends none of.
    (.status) <$> getAccepting c "/api/mcp" "text/event-stream" `shouldReturn` 405
    rpc "initialize" (object ["protocolVersion" .= ("2025-06-18" :: Text), "capabilities" .= object [], "clientInfo" .= object ["name" .= ("test" :: Text), "version" .= ("1" :: Text)]])
      >>= (`shouldSatisfy` has "\"protocolVersion\":\"2025-06-18\"")
    (.status) <$> message (object ["jsonrpc" .= ("2.0" :: Text), "method" .= ("notifications/initialized" :: Text)]) `shouldReturn` 202
    rpc "tools/list" (object []) >>= (`shouldSatisfy` has "\"name\":\"set_tier\"")

    tool "search_papers" (object ["query" .= ("biomedical" :: Text)]) >>= (`shouldSatisfy` Text.isInfixOf "\"tier\":\"workshop\"")
    _ <- tool "set_tier" (object ["venue" .= ("bionlp" :: Text), "tier" .= ("tier1" :: Text)])
    get c alice "/api/papers?q=biomedical" >>= (`shouldSatisfy` has "\"tier\":\"tier1\"")

    _ <- sendJson c alice "PUT" "/api/settings/weights" (encode (object [k .= (1 :: Double) | k <- ["topic", "citations", "authors", "venue"]]))
    _ <- tool "set_weights" (object ["citations" .= (3 :: Double)])
    ((.body) <$> get c alice "/api/settings/weights") `shouldReturn` "{\"topic\":1.0,\"citations\":3.0,\"authors\":1.0,\"venue\":1.0}"

    rpc "tools/call" (object ["name" .= ("set_star" :: Text), "arguments" .= object []]) >>= (`shouldSatisfy` has "\"isError\":true")
    message (object ["jsonrpc" .= ("2.0" :: Text), "id" .= Null, "method" .= ("ping" :: Text)]) >>= (`shouldSatisfy` has "\"code\":-32600")

    seed <- insertPaper c (fixture "Seed paper" (fromGregorian 2026 3 1)) {embedding = Just (embeddingAlong [(0, 1)])}
    _ <- insertPaper c (fixture "Public neighbour" (fromGregorian 2026 3 1)) {embedding = Just (embeddingAlong [(0, 0.9), (1, 0.1)])}
    private <- insertPaper c (fixture "Private neighbour" (fromGregorian 2026 3 1)) {embedding = Just (embeddingAlong [(0, 0.95), (1, 0.05)])}
    exec c ("update papers set imported = true where id = " <> showText private)
    similar <- tool "similar_papers" (object ["paperId" .= seed])
    similar `shouldSatisfy` Text.isInfixOf "Public neighbour"
    similar `shouldNotSatisfy` Text.isInfixOf "Private neighbour"
    tool "get_papers" (object ["paperIds" .= [seed, private]]) >>= (`shouldNotSatisfy` Text.isInfixOf "Private neighbour")

    sendJson c alice "POST" "/api/tokens" (fields [("name", "Claude Code")]) >>= (`shouldSatisfy` has "choose another name")

    pdf <- LBS.readFile "test/fixtures/text.pdf"
    _ <- putBytes c alice ("/api/papers/" <> showText seed <> "/pdf") pdf
    tool "read_paper" (object ["paperId" .= seed, "fromPage" .= (2 :: Int)]) >>= (`shouldSatisfy` Text.isInfixOf "[page 2]\nResults on the wombat benchmark")
    tool "add_to_library" (object ["paper" .= ("https://arxiv.org/abs/cmp-lg/9710001" :: Text)]) >>= (`shouldSatisfy` Text.isInfixOf "\"status\":\"toRead\"")

textOf :: Response -> Text
textOf = textAt ["result", "content", "0", "text"]

textAt :: [Text] -> Response -> Text
textAt path response = fromMaybe (error ("no " <> show path <> " in " <> Text.unpack response.body)) (go path =<< decode (LBS.fromStrict (encodeUtf8 response.body)))
  where
    go [] (String t) = Just t
    go (key : rest) (Object o) = go rest =<< KeyMap.lookup (Key.fromText key) o
    go (index : rest) (Array items) = go rest =<< listToMaybe (drop (read (Text.unpack index)) (toList items))
    go _ _ = Nothing

alice :: Maybe Text
alice = Just "alice"
