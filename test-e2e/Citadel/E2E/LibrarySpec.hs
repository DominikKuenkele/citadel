module Citadel.E2E.LibrarySpec (spec) where

import Citadel.App (Env (..))
import Citadel.E2E.Harness
import Citadel.Files qualified
import Citadel.Pipeline.Ingest (mergeDuplicates)
import Citadel.Pipeline.Pdfs (cleanUpFiles)
import Control.Monad (forM_)
import Data.Text qualified as Text
import Data.Time (addUTCTime, fromGregorian, getCurrentTime)
import System.Directory (createDirectoryIfMissing, listDirectory, removeFile, setModificationTime)
import System.FilePath (takeFileName, (</>))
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
      -- The kept version's PDF was removed; the copy's live one wins.
      exec c "insert into paper_files (user_id, paper_id, kind, sha256, size, source, deleted) select 1, id, 'pdf', case title when 'Kept' then 'removed' else 'live' end, 1, 'upload', title = 'Kept' from papers where title in ('Kept', 'Copy two')"
      _ <- runApp' c mergeDuplicates
      queryText c "select count(*) || ' ' || string_agg(e.status || ' ' || e.starred || ' ' || e.note, ',') from library_entries e join papers p on p.id = e.paper_id where p.arxiv_id = '2601.00001'"
        `shouldReturn` "1 read true Same note"
      queryText c "select p.title from entry_groups g join papers p on p.id = g.paper_id" `shouldReturn` "Kept"
      queryText c "select p.title || ' ' || f.sha256 || ' ' || f.deleted from paper_files f join papers p on p.id = f.paper_id" `shouldReturn` "Kept live false"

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

    it "exports the BibTeX of the library or a group, keeping each paper's citation key" $ \c -> do
      anthology <- insertPaper c (fixture "Second Workshop on Sign Language Processing" day) {aclId = Just "2026.wslp-1.1"}
      exec c ("update papers set acl_bibtex = '@inproceedings{singh-etal-2026-second,\n    month = oct\n}' where id = " <> showText anthology)
      preprint <- insertPaper c (fixture "Parsing with Grammars" day) {arxivId = Just "2601.08892", authors = ["Ada Lovelace"]}
      _ <- insertPaper c (fixture "Not in the library" day)
      forM_ [anthology, preprint] $ \paper -> post c alice ("/papers/" <> showText paper <> "/star") [("starred", "true")]

      library <- get c alice "/library/export.bib?shelf=starred"
      library `shouldSatisfy` has "@inproceedings{singh-etal-2026-second,\n    month = oct\n}"
      library `shouldSatisfy` has "@misc{lovelace-2026-parsing,"
      library `shouldSatisfy` has "eprint = {2601.08892}"
      library `shouldNotSatisfy` has "Not in the library"
      queryText c "select string_agg(key, ' ' order by key) from citation_keys" `shouldReturn` "lovelace-2026-parsing singh-etal-2026-second"

      _ <- post c alice "/library/groups" [("name", "Thesis"), ("parent", "")]
      thesis <- queryText c "select id::text from library_groups"
      _ <- post c alice ("/papers/" <> showText preprint <> "/groups") [("group", thesis), ("member", "true")]
      byGroup <- get c alice ("/library/export.bib?group=" <> thesis)
      byGroup `shouldSatisfy` has "@misc{lovelace-2026-parsing,"
      byGroup `shouldNotSatisfy` has "singh-etal"

      -- A key stays once given, even if the paper's data would make another one now, and
      -- even if the paper leaves the library and comes back.
      exec c ("update papers set title = 'Grammars Revisited' where id = " <> showText preprint)
      _ <- post c alice ("/papers/" <> showText preprint <> "/star") [("starred", "false")]
      _ <- post c alice ("/papers/" <> showText preprint <> "/groups") [("group", thesis), ("member", "false")]
      queryText c ("select count(*)::text from library_entries where paper_id = " <> showText preprint) `shouldReturn` "0"
      _ <- post c alice ("/papers/" <> showText preprint <> "/star") [("starred", "true")]
      get c alice ("/papers/" <> showText preprint <> "/bibtex") >>= (`shouldSatisfy` has "@misc{lovelace-2026-parsing,")

      -- Until its Anthology entry is imported, an Anthology paper's key isn't kept.
      waiting <- insertPaper c (fixture "Waiting for the Anthology" day) {aclId = Just "2026.acl-long.7"}
      _ <- post c alice ("/papers/" <> showText waiting <> "/star") [("starred", "true")]
      get c alice ("/papers/" <> showText waiting <> "/bibtex") >>= (`shouldSatisfy` has "this key may still change")
      queryText c ("select count(*)::text from citation_keys where paper_id = " <> showText waiting) `shouldReturn` "0"
      (.status) <$> get c (Just "bob") ("/papers/" <> showText preprint <> "/bibtex") `shouldReturn` 404

    it "imports a paper's PDF from its source, serves it under the paper's name, and replaces or removes it" $ \c -> do
      paper <- insertPaper c (fixture "Hierarchical Low-Rank Reparameterization" day) {arxivId = Just "2610.37068", aclId = Just "2026.trustnlp-main.4", authors = ["Ada Lovelace"]}
      let url suffix = "/papers/" <> showText paper <> "/pdf" <> suffix
      _ <- post c alice (url "/import") []
      opened <- get c alice (url "")
      opened.body `shouldBe` "%PDF-1.7 Anthology 2026.trustnlp-main.4"
      header "Content-Type" opened `shouldBe` Just "application/pdf"
      header "Content-Disposition" opened `shouldSatisfy` maybe False (Text.isInfixOf "filename=\"lovelace-2026-hierarchical - Hierarchical Low-Rank Reparameterization.pdf\"")
      -- Opening it reads the key the paper would get, without giving it out.
      queryText c "select count(*)::text from citation_keys" `shouldReturn` "0"
      -- The PDF alone puts the paper into the library.
      get c alice "/library" >>= (`shouldSatisfy` has "Hierarchical Low-Rank Reparameterization")

      imported <- queryText c "select revision::text from paper_files"
      _ <- putBytes c alice (url "") "%PDF-1.7 my annotated copy"
      ((.body) <$> get c alice (url "")) `shouldReturn` "%PDF-1.7 my annotated copy"
      refused <- putBytes c alice (url "") "<html>not a pdf</html>"
      (refused.status, refused.body) `shouldBe` (409, "That isn't a PDF.")
      queryText c ("select source || ' ' || (revision > " <> imported <> ") || ' ' || deleted from paper_files") `shouldReturn` "upload true false"

      -- A file gone from disk, say after restoring only the database, is not found.
      stored <- listStoredPaths c.env.envPdfDir
      forM_ stored removeFile
      (.status) <$> get c alice (url "") `shouldReturn` 404

      _ <- delete c alice (url "")
      (.status) <$> get c alice (url "") `shouldReturn` 404
      queryText c "select deleted::text from paper_files" `shouldReturn` "true"
      queryText c "select count(*)::text from library_entries" `shouldReturn` "0"
      (.status) <$> get c (Just "bob") (url "") `shouldReturn` 404

      -- A preprint's PDF comes from arXiv, which names the version it served.
      preprint <- insertPaper c (fixture "Only on arXiv" day) {arxivId = Just "2601.08892"}
      _ <- post c alice ("/papers/" <> showText preprint <> "/pdf/import") []
      queryText c ("select source || ' ' || detail from paper_files where paper_id = " <> showText preprint) `shouldReturn` "arxiv 2601.08892v2.pdf"

      -- When the Anthology fails, the import goes on to arXiv.
      both <- insertPaper c (fixture "Anthology unavailable" day) {arxivId = Just "2602.00001", aclId = Just "2026.unavailable-1.1"}
      _ <- post c alice ("/papers/" <> showText both <> "/pdf/import") []
      queryText c ("select source from paper_files where paper_id = " <> showText both) `shouldReturn` "arxiv"

      (.status) <$> putBytes c alice "/papers/999999/pdf" "%PDF-1.7 for nothing" `shouldReturn` 409

    it "deletes stored files no PDF refers to any more, but only once they are an hour old" $ \c -> do
      paper <- insertPaper c (fixture "Replaced twice" day)
      let url = "/papers/" <> showText paper <> "/pdf"
          dir = c.env.envPdfDir
      _ <- putBytes c alice url "%PDF-1.7 first"
      _ <- putBytes c alice url "%PDF-1.7 second"
      createDirectoryIfMissing True (dir </> "00")
      writeFile (dir </> "00" </> "00stray.pdf.part") "half"
      hourAgo <- addUTCTime (-7200) <$> getCurrentTime
      old <- listStoredPaths dir
      forM_ old (`setModificationTime` hourAgo)
      -- Written just now, before its row would be saved, and an old file stored again.
      writeFile (dir </> "00" </> "00fresh.pdf") "%PDF-1.7 fresh"
      again <- Citadel.Files.store dir "%PDF-1.7 first"

      runApp' c cleanUpFiles
      remaining <- listStoredPaths dir
      map takeFileName remaining `shouldSatisfy` (\names -> length names == 3 && "00fresh.pdf" `elem` names && Text.unpack again <> ".pdf" `elem` names)
      ((.body) <$> get c alice url) `shouldReturn` "%PDF-1.7 second"

    it "only puts papers into the user's own groups" $ \c -> do
      paper <- insertPaper c (fixture "Some paper" day)
      _ <- post c alice "/library/groups" [("name", "Alice's group"), ("parent", "")]
      group <- queryText c "select id::text from library_groups"
      (.status) <$> post c (Just "bob") ("/papers/" <> showText paper <> "/groups") [("group", group), ("member", "true")] `shouldReturn` 404
      queryText c "select count(*)::text from library_entries" `shouldReturn` "0"
  where
    alice = Just "alice"
    day = fromGregorian 2026 3 1

listStoredPaths :: FilePath -> IO [FilePath]
listStoredPaths dir = do
  shards <- listDirectory dir
  concat <$> mapM (\shard -> map ((dir </> shard) </>) <$> listDirectory (dir </> shard)) shards
