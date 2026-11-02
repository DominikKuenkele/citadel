module Citadel.E2E.TopicsSpec (spec) where

import Citadel.E2E.Harness
import Citadel.E2E.Upstream (Upstream (..), embeddingAlong)
import Citadel.E2E.Upstream qualified as Upstream
import Data.IORef (writeIORef)
import Data.Text (Text)
import Data.Time (fromGregorian)
import Test.Hspec

spec :: Spec
spec = around withCitadel $ describe "topics" $ do
  it "seeds a topic by arXiv or Anthology id or link" $ \c -> do
    _ <- insertPaper c (fixture "Preprint seed" day) {arxivId = Just "2605.19220"}
    _ <- insertPaper c (fixture "Anthology seed" day) {aclId = Just "2024.acl-long.1"}
    topicId <- newTopic c
    _ <- addSeed c topicId "https://arxiv.org/abs/2605.19220v2"
    page <- addSeed c topicId "https://aclanthology.org/2024.acl-long.1/"
    page `shouldSatisfy` has "Preprint seed"
    page `shouldSatisfy` has "Anthology seed"

  it "explains ids it can't seed with" $ \c -> do
    topicId <- newTopic c
    addSeed c topicId "2099.acl-long.9999" >>= (`shouldSatisfy` has "Not in the ACL Anthology: 2099.acl-long.9999")
    addSeed c topicId "attention is all you need" >>= (`shouldSatisfy` has "Not an arXiv or ACL Anthology id")

  it "imports an unknown arXiv seed and enriches it in the background" $ \c -> do
    writeIORef c.upstream.s2Papers [Upstream.S2Paper {Upstream.corpusId = 7, Upstream.arxivId = Just "cmp-lg/9710001", Upstream.aclId = Nothing, Upstream.citationCount = 1, Upstream.venue = "arXiv.org", Upstream.tldr = "", Upstream.embedding = embeddingAlong [(3, 1)], Upstream.hIndexes = []}]
    topicId <- newTopic c
    addSeed c topicId "cmp-lg/9710001" >>= (`shouldSatisfy` has "Use of Weighted Finite State Transducers")
    eventually (("true" ==) <$> queryText c "select (embedding is not null)::text from papers where arxiv_id = 'cmp-lg/9710001'")
    get c alice "/topics" >>= (`shouldSatisfy` has "embedded")

  it "lets paper cards add, switch, clear and pick seeds" $ \c -> do
    paperId <- insertPaper c (fixture "Card paper" day)
    topicId <- newTopic c
    let base = "/topics/" <> topicId <> "/papers/" <> showText paperId
        polarity = queryText c ("select coalesce(string_agg(polarity, ','), 'none') from topic_seeds where paper_id = " <> showText paperId)
    _ <- post c alice (base <> "/more") []
    polarity `shouldReturn` "positive"
    _ <- post c alice (base <> "/less") []
    polarity `shouldReturn` "negative"
    _ <- delete c alice (base <> "/seed")
    polarity `shouldReturn` "none"

    get c alice "/?days=" >>= (`shouldSatisfy` has "Seed of topic…")
    post c alice ("/papers/" <> showText paperId <> "/seed") [("topic", topicId)] >>= (`shouldSatisfy` has "✓ Seed of Topic")
    polarity `shouldReturn` "positive"

  it "removes seeds" $ \c -> do
    paperId <- insertPaper c (fixture "Removable seed" day) {arxivId = Just "2605.19220"}
    topicId <- newTopic c
    _ <- addSeed c topicId "2605.19220"
    delete c alice ("/topics/" <> topicId <> "/seeds/" <> showText paperId) >>= (`shouldNotSatisfy` has "Removable seed")
  where
    day = fromGregorian 2026 3 1

alice :: Maybe Text
alice = Just "alice"

newTopic :: Citadel -> IO Text
newTopic c = do
  _ <- post c alice "/topics" [("name", "Topic")]
  queryText c "select id::text from topics"

addSeed :: Citadel -> Text -> Text -> IO Response
addSeed c topicId ref = post c alice ("/topics/" <> topicId <> "/seeds") [("paper", ref)]
