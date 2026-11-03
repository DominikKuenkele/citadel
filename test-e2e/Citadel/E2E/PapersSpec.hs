module Citadel.E2E.PapersSpec (spec) where

import Citadel.E2E.Harness
import Citadel.E2E.Upstream (embeddingAlong)
import Control.Monad (forM_)
import Data.Time (addDays, fromGregorian, getCurrentTime, utctDay)
import Test.Hspec

spec :: Spec
spec = around withCitadel $ describe "the paper list" $ do
  it "shows all papers on a first visit, and the last days when asked" $ \c -> do
    today <- utctDay <$> getCurrentTime
    _ <- insertPaper c (fixture "Fresh paper" today)
    _ <- insertPaper c (fixture "Month old paper" (addDays (-30) today))
    everything <- get c alice "/"
    everything `shouldSatisfy` has "Fresh paper"
    everything `shouldSatisfy` has "Month old paper"
    lastWeek <- get c alice "/?days=7"
    lastWeek `shouldSatisfy` has "Fresh paper"
    lastWeek `shouldNotSatisfy` has "Month old paper"

  it "finds papers by word prefixes of their title and authors" $ \c -> do
    _ <- insertPaper c (fixture "Neural Machine Translation" day) {authors = ["Grace Hopper"]}
    _ <- insertPaper c (fixture "Parsing with Grammars" day)
    forM_ ["transl", "hopp", "neural mach"] $ \q -> do
      page <- get c alice ("/?days=&q=" <> q)
      page `shouldSatisfy` has "Neural Machine Translation"
      page `shouldNotSatisfy` has "Parsing with Grammars"

  it "filters by a date range and sorts by date in either direction" $ \c -> do
    _ <- insertPaper c (fixture "January paper" (fromGregorian 2020 1 15))
    _ <- insertPaper c (fixture "June paper" (fromGregorian 2020 6 15))
    _ <- insertPaper c (fixture "Next year paper" (fromGregorian 2021 1 15))
    oldestFirst <- get c alice "/?days=&from=2020-01-01&to=2020-12-31&sort=recency&dir=asc"
    oldestFirst `shouldSatisfy` appearsBefore "January paper" "June paper"
    oldestFirst `shouldNotSatisfy` has "Next year paper"
    get c alice "/?days=&from=2020-01-01&to=2020-12-31&sort=recency&dir=desc" >>= (`shouldSatisfy` appearsBefore "June paper" "January paper")

  it "pages through the results" $ \c -> do
    forM_ [1 .. 25 :: Int] $ \i -> insertPaper c (fixture ("Paper " <> showText i) day)
    first <- get c alice "/?days="
    first `shouldSatisfy` has "25 papers"
    cards first `shouldBe` 20
    cards <$> get c alice "/?days=&page=2" `shouldReturn` 5

  it "ranks by fit to a topic's seeds and drops papers below the minimum fit" $ \c -> do
    seed <- insertPaper c (fixture "Seed paper" day) {arxivId = Just "2605.00001", embedding = Just (embeddingAlong [(0, 1)])}
    _ <- insertPaper c (fixture "Close paper" day) {embedding = Just (embeddingAlong [(0, 0.9), (1, 0.1)])}
    _ <- insertPaper c (fixture "Far paper" day) {embedding = Just (embeddingAlong [(1, 1)])}
    _ <- insertPaper c (fixture "Other model paper" day) {embedding = Just (embeddingAlong [(0, 1)]), embeddingModel = Just "old-model"}
    _ <- post c alice "/topics" [("name", "Topic")]
    topicId <- queryText c "select id::text from topics"
    _ <- post c alice ("/topics/" <> topicId <> "/seeds") [("paper", "2605.00001")]
    queryText c ("select count(*)::text from topic_seeds where paper_id = " <> showText seed) `shouldReturn` "1"

    get c alice ("/?days=&sort=topic&topic=" <> topicId) >>= (`shouldSatisfy` appearsBefore "Close paper" "Far paper")
    filtered <- get c alice ("/?days=&sort=topic&min=0.5&topic=" <> topicId)
    filtered `shouldSatisfy` has "Close paper"
    filtered `shouldNotSatisfy` has "Far paper"
    -- Its vector matches the seed's exactly, but comes from another model, so it isn't compared.
    filtered `shouldNotSatisfy` has "Other model paper"

  it "shows each paper's venue tier" $ \c -> do
    _ <- insertPaper c (fixture "Mainconf" day) {aclId = Just "2024.acl-long.1"}
    _ <- insertPaper c (fixture "Oldmain" day) {aclId = Just "P19-1001"}
    _ <- insertPaper c (fixture "Workshopped" day) {aclId = Just "2024.bionlp-1.1"}
    _ <- insertPaper c (fixture "Unreviewed" day) {arxivId = Just "2605.00002"}
    forM_ [("Mainconf", "Tier 1"), ("Oldmain", "Tier 1"), ("Workshopped", "Workshop"), ("Unreviewed", "Preprint")] $ \(title, tier) ->
      get c alice ("/?days=&q=" <> title) >>= (`shouldSatisfy` has (">" <> tier <> "</span>"))
  it "filters by venue and suggests venues by key or proceedings title" $ \c -> do
    _ <- insertPaper c (fixture "At ACL" day) {aclId = Just "2024.acl-long.1"}
    _ <- insertPaper c (fixture "At Interspeech" day) {s2Venue = Just "Interspeech"}
    page <- get c alice "/?venue=acl"
    page `shouldSatisfy` has "At ACL"
    page `shouldNotSatisfy` has "At Interspeech"
    suggestions <- get c alice "/venue-suggestions?path=/&venue=speech&q=transl"
    suggestions `shouldSatisfy` has "href=\"/?q=transl&amp;"
    suggestions `shouldSatisfy` has "venue=Interspeech&amp;"
    suggestions `shouldNotSatisfy` has "acl"
  where
    alice = Just "alice"
    day = fromGregorian 2026 3 1
