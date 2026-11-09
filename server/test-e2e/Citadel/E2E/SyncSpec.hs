module Citadel.E2E.SyncSpec (spec) where

import Citadel.E2E.Harness
import Data.Aeson (Value (..), decodeStrict, encode, object, (.=))
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KeyMap
import Data.Foldable (toList)
import Data.Int (Int64)
import Data.Scientific (floatingOrInteger)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (encodeUtf8)
import Data.Time (fromGregorian)
import Test.Hspec

spec :: Spec
spec = around withCitadel $
  describe "syncing a device" $ do
    it "sends the whole library first, then what changed, and what left" $ \c -> do
      kept <- insertPaper c (fixture "Kept paper" day)
      leaving <- insertPaper c (fixture "Leaving paper" day)
      _ <- insertPaper c (fixture "Not in the library" day)
      _ <- star c alice kept True
      _ <- star c alice leaving True

      first <- pullSince c 0
      paperIds first `shouldMatchList` [kept, leaving]
      removedIds first `shouldBe` []
      nothing <- pullSince c (revisionOf first)
      paperIds nothing `shouldBe` []

      -- A change, a paper leaving, and a change made through the group tree.
      _ <- sendJson c alice "PUT" (paperUrl kept "/status") "{\"status\":\"toRead\"}"
      _ <- star c alice leaving False
      next <- pullSince c (revisionOf first)
      paperIds next `shouldBe` [kept]
      removedIds next `shouldBe` [leaving]
      next `shouldSatisfy` has "\"status\":\"toRead\""

      _ <- sendJson c alice "POST" "/api/groups" (fields [("name", "Thesis")])
      thesis <- queryText c "select id::text from library_groups"
      _ <- sendJson c alice "PUT" (paperUrl kept ("/groups/" <> thesis)) ""
      afterGroup <- pullSince c (revisionOf next)
      paperIds afterGroup `shouldBe` [kept]
      afterGroup `shouldSatisfy` has "\"name\":\"Thesis\""

      -- Deleting the group takes the membership along, which devices have to hear about.
      _ <- sendJson c alice "DELETE" ("/api/groups/" <> thesis) ""
      afterDelete <- pullSince c (revisionOf afterGroup)
      paperIds afterDelete `shouldBe` [kept]

    it "scores the library as the paper list does, scaled by the whole collection" $ \c -> do
      kept <- insertPaper c (fixture "Kept paper" day) {citations = 10}
      _ <- insertPaper c (fixture "Most cited, not kept" day) {citations = 1000}
      _ <- star c alice kept True
      listed <- get c alice "/api/papers"
      pulled <- pullSince c 0
      let scoreIn items = [KeyMap.lookup "score" item | Object item <- items, KeyMap.lookup "paperId" item == Just (Number (fromIntegral kept))]
          listScore = case field "papers" listed of
            Just (Array papers) -> scoreIn (toList papers)
            _ -> []
          pullScore = case field "papers" pulled of
            Just (Array papers) -> scoreIn [item | Object p <- toList papers, Just item <- [KeyMap.lookup "paper" p]]
            _ -> []
      pullScore `shouldBe` listScore
      length listScore `shouldBe` 1

    it "names the content of a stored PDF, and notices when it goes" $ \c -> do
      paper <- insertPaper c (fixture "With a PDF" day)
      _ <- putBytes c alice (paperUrl paper "/pdf") "%PDF-1.7 mine"
      withPdf <- pullSince c 0
      hash <- queryText c "select sha256 from paper_files"
      withPdf `shouldSatisfy` has ("\"pdf\":\"" <> hash <> "\"")
      _ <- sendJson c alice "PUT" (paperUrl paper "/star") "{\"starred\":true}"
      _ <- sendJson c alice "DELETE" (paperUrl paper "/pdf") ""
      without <- pullSince c (revisionOf withPdf)
      paperIds without `shouldBe` [paper]
      without `shouldNotSatisfy` has "\"pdf\":"

    it "applies what a device did offline, in order, giving new groups their real ids" $ \c -> do
      paper <- insertPaper c (fixture "Offline paper" day)
      let changes =
            encode $
              object
                [ "changes"
                    .= [ object ["change" .= ("setStar" :: Text), "paperId" .= paper, "starred" .= True],
                         object ["change" .= ("createGroup" :: Text), "groupId" .= (-1 :: Int), "name" .= ("Offline" :: Text)],
                         object ["change" .= ("createGroup" :: Text), "groupId" .= (-2 :: Int), "parent" .= (-1 :: Int), "name" .= ("Nested" :: Text)],
                         object ["change" .= ("joinGroup" :: Text), "paperId" .= paper, "groupId" .= (-2 :: Int)]
                       ]
                ]
      answer <- sendJson c alice "POST" "/api/sync" changes
      answer `shouldSatisfy` has "\"results\":[{\"outcome\":\"applied\"},{\"outcome\":\"applied\"},{\"outcome\":\"applied\"},{\"outcome\":\"applied\"}]"
      answer `shouldSatisfy` has "\"temporary\":-1"
      answer `shouldSatisfy` has "\"temporary\":-2"
      queryText c "select string_agg(coalesce(p.name, '-') || '>' || g.name, ' ' order by g.id) from library_groups g left join library_groups p on p.id = g.parent_id"
        `shouldReturn` "->Offline Offline>Nested"
      queryText c "select g.name from entry_groups e join library_groups g on g.id = e.group_id" `shouldReturn` "Nested"

      -- The device never saw that answer and sends it all again.
      again <- sendJson c alice "POST" "/api/sync" changes
      again `shouldSatisfy` has "\"results\":[{\"outcome\":\"applied\"},{\"outcome\":\"applied\"},{\"outcome\":\"applied\"},{\"outcome\":\"applied\"}]"
      queryText c "select count(*)::text from library_groups" `shouldReturn` "2"
      queryText c "select count(*)::text from entry_groups" `shouldReturn` "1"

    it "refuses what no longer can be, and goes on with the rest" $ \c -> do
      paper <- insertPaper c (fixture "Refused paper" day)
      other <- insertPaper c (fixture "Other paper" day)
      _ <- sendJson c alice "POST" "/api/groups" (fields [("name", "Gone")])
      gone <- queryText c "select id::text from library_groups"
      _ <- sendJson c alice "DELETE" ("/api/groups/" <> gone) ""
      answer <-
        sendJson c alice "POST" "/api/sync" . encode $
          object
            [ "changes"
                .= [ object ["change" .= ("joinGroup" :: Text), "paperId" .= paper, "groupId" .= (read (Text.unpack gone) :: Int)],
                     object ["change" .= ("setStar" :: Text), "paperId" .= (999999 :: Int), "starred" .= True],
                     object ["change" .= ("setStar" :: Text), "paperId" .= other, "starred" .= True]
                   ]
            ]
      answer `shouldSatisfy` has "That group no longer exists."
      answer `shouldSatisfy` has "This paper no longer exists."
      answer `shouldSatisfy` has "{\"outcome\":\"applied\"}]"
      queryText c "select count(*)::text from library_entries" `shouldReturn` "1"

    it "keeps each user's changes to themselves" $ \c -> do
      paper <- insertPaper c (fixture "Alice's paper" day)
      _ <- star c alice paper True
      bobs <- sendJson c bob "GET" "/api/sync?since=0" ""
      bobs `shouldNotSatisfy` has "Alice's paper"
      (.status) <$> sendJson c Nothing "GET" "/api/sync?since=0" "" `shouldReturn` 401
  where
    day = fromGregorian 2026 3 1

alice, bob :: Maybe Text
alice = Just "alice"
bob = Just "bob"

paperUrl :: Int64 -> Text -> Text
paperUrl paper suffix = "/api/papers/" <> showText paper <> suffix

star :: Citadel -> Maybe Text -> Int64 -> Bool -> IO Response
star c user paper on = sendJson c user "PUT" (paperUrl paper "/star") (encode (object ["starred" .= on]))

pullSince :: Citadel -> Int64 -> IO Response
pullSince c since = get c alice ("/api/sync?since=" <> showText since)

field :: Text -> Response -> Maybe Value
field name response = case decodeStrict (encodeUtf8 response.body) of
  Just (Object answer) -> KeyMap.lookup (Key.fromText name) answer
  _ -> Nothing

number :: Value -> Int64
number = \case
  Number n -> either (\d -> floor (d :: Double)) id (floatingOrInteger n)
  _ -> 0

revisionOf :: Response -> Int64
revisionOf = maybe 0 number . field "revision"

removedIds :: Response -> [Int64]
removedIds response = case field "removed" response of
  Just (Array ids) -> map number (toList ids)
  _ -> []

paperIds :: Response -> [Int64]
paperIds response = case field "papers" response of
  Just (Array papers) -> [number i | Object p <- toList papers, Just (Object item) <- [KeyMap.lookup "paper" p], Just i <- [KeyMap.lookup "paperId" item]]
  _ -> []
