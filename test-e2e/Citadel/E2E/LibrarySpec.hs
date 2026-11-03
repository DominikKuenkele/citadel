module Citadel.E2E.LibrarySpec (spec) where

import Citadel.E2E.Harness
import Citadel.Pipeline.Ingest (mergeDuplicates)
import Data.Time (fromGregorian)
import Test.Hspec

spec :: Spec
spec = around withCitadel $
  describe "the library" $ do
    it "keeps papers on the reading list, read and starred papers apart, all of them in the library" $ \c -> do
      toRead <- insertPaper c (fixture "Paper to read" day)
      keeper <- insertPaper c (fixture "Paper to keep" day)
      _ <- insertPaper c (fixture "Paper never marked" day)
      _ <- post c alice ("/papers/" <> showText toRead <> "/status") [("status", "to-read")]
      _ <- post c alice ("/papers/" <> showText keeper <> "/star") [("starred", "true")]

      let tab path = get c alice ("/library" <> path)
      tab "/reading-list" >>= (`shouldSatisfy` has "Paper to read")
      tab "/reading-list" >>= (`shouldNotSatisfy` has "Paper to keep")
      tab "/starred" >>= (`shouldSatisfy` has "Paper to keep")
      tab "/starred" >>= (`shouldNotSatisfy` has "Paper to read")
      everything <- tab ""
      everything `shouldSatisfy` has "Paper to read"
      everything `shouldSatisfy` has "Paper to keep"
      everything `shouldNotSatisfy` has "Paper never marked"

      (.status) <$> post c alice ("/papers/" <> showText toRead <> "/status") [("status", "Read")] `shouldReturn` 400
      tab "/reading-list" >>= (`shouldSatisfy` has "Paper to read")

      -- Reading it takes it off the reading list.
      _ <- post c alice ("/papers/" <> showText toRead <> "/status") [("status", "read")]
      tab "/reading-list" >>= (`shouldNotSatisfy` has "Paper to read")
      tab "/read" >>= (`shouldSatisfy` has "Paper to read")

    it "keeps a note on a paper, and drops a paper from the library once nothing is left on it" $ \c -> do
      paper <- insertPaper c (fixture "Annotated paper" day)
      let url action = "/papers/" <> showText paper <> "/" <> action
      _ <- post c alice (url "note") [("note", "Compare with section 3")]
      get c alice "/library" >>= (`shouldSatisfy` has "Compare with section 3")
      _ <- post c alice (url "status") [("status", "to-read")]
      _ <- post c alice (url "note") [("note", "  ")]
      get c alice "/library" >>= (`shouldSatisfy` has "Annotated paper")
      _ <- post c alice (url "status") [("status", "")]
      get c alice "/library" >>= (`shouldNotSatisfy` has "Annotated paper")
      queryText c "select count(*)::text from library_entries" `shouldReturn` "0"
    it "merges a user's entries when several copies of a paper merge into one" $ \c -> do
      _ <- get c alice "/library"
      exec
        c
        "insert into papers (arxiv_id, s2_corpus_id, oa_work_id, title, abstract, authors, published_on) values ('2601.00001', 77, 'W1', 'Kept', 'x', '{}', '2026-01-01');\
        \ insert into papers (acl_id, s2_corpus_id, title, abstract, authors, published_on) values ('2026.acl-long.1', 77, 'Copy one', 'x', '{}', '2026-01-01');\
        \ insert into papers (acl_id, oa_work_id, title, abstract, authors, published_on) values ('2026.acl-long.2', 'W1', 'Copy two', 'x', '{}', '2026-01-01');\
        \ insert into library_entries (user_id, paper_id, status, starred, note)\
        \ select 1, id, case title when 'Kept' then 'to-read' when 'Copy one' then 'read' end, title = 'Copy two', 'Same note' from papers"
      _ <- runApp' c mergeDuplicates
      queryText c "select count(*) || ' ' || string_agg(e.status || ' ' || e.starred || ' ' || e.note, ',') from library_entries e join papers p on p.id = e.paper_id where p.arxiv_id = '2601.00001'"
        `shouldReturn` "1 read true Same note"
  where
    alice = Just "alice"
    day = fromGregorian 2026 3 1
