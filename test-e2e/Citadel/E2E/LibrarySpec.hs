module Citadel.E2E.LibrarySpec (spec) where

import Citadel.E2E.Harness
import Citadel.Pipeline.Ingest (mergeDuplicates)
import Control.Monad (forM_)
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
      exec c "insert into library_groups (user_id, name) values (1, 'Group'); insert into entry_groups select 1, id, 1 from papers where title = 'Copy two'"
      _ <- runApp' c mergeDuplicates
      queryText c "select count(*) || ' ' || string_agg(e.status || ' ' || e.starred || ' ' || e.note, ',') from library_entries e join papers p on p.id = e.paper_id where p.arxiv_id = '2601.00001'"
        `shouldReturn` "1 read true Same note"
      queryText c "select p.title from entry_groups g join papers p on p.id = g.paper_id" `shouldReturn` "Kept"

    it "groups papers in nested groups, shows a group with its subgroups, and deletes them together" $ \c -> do
      paper <- insertPaper c (fixture "Grouped paper" day)
      _ <- insertPaper c (fixture "Ungrouped paper" day)
      _ <- post c alice "/library/groups" [("name", "Thesis"), ("parent", "")]
      thesis <- queryText c "select id::text from library_groups where name = 'Thesis'"
      _ <- post c alice "/library/groups" [("name", "Related work"), ("parent", thesis)]
      related <- queryText c "select id::text from library_groups where name = 'Related work'"
      post c alice "/library/groups" [("name", "Related work"), ("parent", thesis)] >>= (`shouldSatisfy` has "There already is a group Related work there.")

      _ <- post c alice ("/papers/" <> showText paper <> "/groups") [("group", related), ("member", "true")]
      byThesis <- get c alice ("/library?group=" <> thesis)
      byThesis `shouldSatisfy` has "Grouped paper"
      byThesis `shouldNotSatisfy` has "Ungrouped paper"
      byThesis `shouldSatisfy` has "Thesis / Related work"

      _ <- delete c alice ("/library/groups/" <> thesis)
      queryText c "select count(*)::text from library_groups" `shouldReturn` "0"
      get c alice "/library" >>= (`shouldNotSatisfy` has "Grouped paper")

    it "moves a group among and under others by dragging, but never below itself" $ \c -> do
      forM_ ["Thesis", "Reading group", "Teaching"] $ \name -> post c alice "/library/groups" [("name", name), ("parent", "")]
      let idOf name = queryText c ("select id::text from library_groups where name = " <> lit name)
      thesis <- idOf "Thesis"
      reading <- idOf "Reading group"
      _ <- post c alice ("/library/groups/" <> reading <> "/move") [("parent", thesis), ("position", "0")]
      _ <- post c alice ("/library/groups/" <> thesis <> "/move") [("parent", ""), ("position", "1")]
      queryText c "select string_agg(coalesce(p.name, '-') || '>' || g.name || '@' || g.position, ' ' order by g.name) from library_groups g left join library_groups p on p.id = g.parent_id"
        `shouldReturn` "Thesis>Reading group@0 ->Teaching@0 ->Thesis@1"
      (.status) <$> post c alice ("/library/groups/" <> thesis <> "/move") [("parent", reading), ("position", "0")] `shouldReturn` 409

    it "folds the cards to their header in the compact and the group view" $ \c -> do
      paper <- insertPaper c (fixture "Folded paper" day)
      _ <- post c alice "/library/groups" [("name", "Thesis"), ("parent", "")]
      thesis <- queryText c "select id::text from library_groups"
      _ <- post c alice ("/papers/" <> showText paper <> "/groups") [("group", thesis), ("member", "true")]
      forM_ ["/?view=compact", "/library?view=compact", "/library?tree=on&group=" <> thesis] $ \path -> do
        page <- get c alice path
        page `shouldSatisfy` has "Folded paper"
        page `shouldNotSatisfy` has "Abstract of Folded paper"
        page `shouldSatisfy` has "aria-label=\"Take out of Thesis\""
      treeView <- get c alice ("/library?tree=on&group=" <> thesis)
      treeView `shouldSatisfy` has "id=\"group-tree\""
      -- The filter form keeps the group and the view when searching.
      treeView `shouldSatisfy` has ("name=\"group\" value=\"" <> thesis <> "\"")
      treeView `shouldSatisfy` has "name=\"tree\" value=\"on\""

    it "only puts papers into the user's own groups" $ \c -> do
      paper <- insertPaper c (fixture "Some paper" day)
      _ <- post c alice "/library/groups" [("name", "Alice's group"), ("parent", "")]
      group <- queryText c "select id::text from library_groups"
      (.status) <$> post c (Just "bob") ("/papers/" <> showText paper <> "/groups") [("group", group), ("member", "true")] `shouldReturn` 404
      queryText c "select count(*)::text from library_entries" `shouldReturn` "0"
  where
    alice = Just "alice"
    day = fromGregorian 2026 3 1
