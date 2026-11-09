module Citadel.E2E.TopicsSpec (spec) where

import Citadel.E2E.Harness
import Citadel.E2E.Upstream (Upstream (..))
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
    topicId <- newTopic c alice "Topic"
    _ <- addSeed c alice topicId "https://arxiv.org/abs/2605.19220v2"
    answer <- addSeed c alice topicId "https://aclanthology.org/2024.acl-long.1/"
    answer `shouldSatisfy` has "Preprint seed"
    answer `shouldSatisfy` has "Anthology seed"

  it "explains ids it can't seed with" $ \c -> do
    topicId <- newTopic c alice "Topic"
    addSeed c alice topicId "2099.acl-long.9999" >>= (`shouldSatisfy` has "Not in the ACL Anthology: 2099.acl-long.9999")
    addSeed c alice topicId "attention is all you need" >>= (`shouldSatisfy` has "Not an arXiv or ACL Anthology id")
    sendJson c alice "POST" "/api/topics" (fields [("name", "  ")]) >>= (`shouldSatisfy` has "Topic name is empty.")

  it "imports an unknown arXiv seed and enriches it in the background" $ \c -> do
    writeIORef c.upstream.s2Papers [Upstream.S2Paper {Upstream.corpusId = 7, Upstream.arxivId = Just "cmp-lg/9710001", Upstream.aclId = Nothing, Upstream.doi = Nothing, Upstream.citationCount = 1, Upstream.venue = "arXiv.org", Upstream.hIndexes = []}]
    topicId <- newTopic c alice "Topic"
    addSeed c alice topicId "cmp-lg/9710001" >>= (`shouldSatisfy` has "Use of Weighted Finite State Transducers")
    eventually (("true" ==) <$> queryText c "select exists (select from paper_embeddings e join papers p on p.id = e.paper_id where p.arxiv_id = 'cmp-lg/9710001')::text")
    get c alice "/api/topics" >>= (`shouldSatisfy` has "\"hasEmbedding\":true")

  it "lets paper cards add, switch and clear seeds" $ \c -> do
    paperId <- insertPaper c (fixture "Card paper" day)
    topicId <- newTopic c alice "Topic"
    let url = "/api/topics/" <> topicId <> "/papers/" <> showText paperId <> "/seed"
        polarity = queryText c ("select coalesce(string_agg(polarity, ','), 'none') from topic_seeds where paper_id = " <> showText paperId)
    ((.body) <$> sendJson c alice "PUT" url "{\"polarity\":\"positive\"}") `shouldReturn` "{\"outcome\":\"changed\",\"seed\":\"positive\"}"
    polarity `shouldReturn` "positive"
    _ <- sendJson c alice "PUT" url "{\"polarity\":\"negative\"}"
    polarity `shouldReturn` "negative"
    get c alice ("/api/papers?topic=" <> topicId) >>= (`shouldSatisfy` has "\"seed\":\"negative\"")
    _ <- sendJson c alice "DELETE" url ""
    polarity `shouldReturn` "none"

  it "removes seeds" $ \c -> do
    paperId <- insertPaper c (fixture "Removable seed" day) {arxivId = Just "2605.19220"}
    topicId <- newTopic c alice "Topic"
    _ <- addSeed c alice topicId "2605.19220"
    get c alice "/api/topics" >>= (`shouldSatisfy` has "Removable seed")
    _ <- sendJson c alice "DELETE" ("/api/topics/" <> topicId <> "/papers/" <> showText paperId <> "/seed") ""
    get c alice "/api/topics" >>= (`shouldNotSatisfy` has "Removable seed")
  where
    day = fromGregorian 2026 3 1

alice :: Maybe Text
alice = Just "alice"
