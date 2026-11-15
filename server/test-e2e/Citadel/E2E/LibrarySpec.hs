module Citadel.E2E.LibrarySpec (spec) where

import Citadel.App (Env (..))
import Citadel.E2E.Harness
import Citadel.Files qualified
import Citadel.Pipeline.Ingest (mergeDuplicates)
import Citadel.Pipeline.Pdfs (cleanUpFiles, extractTexts, renderAnnotations)
import Control.Monad (forM_)
import Data.Aeson (decode, withObject, (.:))
import Data.Aeson.Types (parseMaybe)
import Data.ByteString.Lazy qualified as LBS
import Data.Int (Int64)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (encodeUtf8)
import Data.Time (addUTCTime, fromGregorian, getCurrentTime)
import System.Directory (createDirectoryIfMissing, listDirectory, removeFile, setModificationTime)
import System.FilePath (takeExtension, takeFileName, (</>))
import Test.Hspec

spec :: Spec
spec = around withCitadel $
  describe "the library" $ do
    it "keeps papers on the reading list, read and starred papers apart, all of them in the library" $ \c -> do
      toRead <- insertPaper c (fixture "Paper to read" day)
      keeper <- insertPaper c (fixture "Paper to keep" day)
      _ <- insertPaper c (fixture "Paper never marked" day)
      _ <- send c "PUT" (paperUrl toRead "/status") "{\"status\":\"toRead\"}"
      _ <- send c "PUT" (paperUrl keeper "/star") "{\"starred\":true}"

      shelf c "reading-list" >>= (`shouldSatisfy` has "Paper to read")
      shelf c "reading-list" >>= (`shouldNotSatisfy` has "Paper to keep")
      shelf c "library&starred" >>= (`shouldSatisfy` has "Paper to keep")
      shelf c "library&starred" >>= (`shouldNotSatisfy` has "Paper to read")
      everything <- shelf c "library"
      everything `shouldSatisfy` has "Paper to read"
      everything `shouldSatisfy` has "Paper to keep"
      everything `shouldNotSatisfy` has "Paper never marked"

      _ <- send c "PUT" (paperUrl keeper "/status") "{\"status\":\"toRead\"}"
      titles <$> shelf c "reading-list&starred" `shouldReturn` ["Paper to keep"]
      _ <- send c "PUT" (paperUrl keeper "/status") "{}"

      (.status) <$> send c "PUT" (paperUrl toRead "/status") "{\"status\":\"Read\"}" `shouldReturn` 400
      shelf c "reading-list" >>= (`shouldSatisfy` has "Paper to read")

      _ <- send c "PUT" (paperUrl toRead "/status") "{\"status\":\"haveRead\"}"
      shelf c "reading-list" >>= (`shouldNotSatisfy` has "Paper to read")
      shelf c "read" >>= (`shouldSatisfy` has "Paper to read")

    it "drops a paper from the library once nothing is left on it" $ \c -> do
      paper <- insertPaper c (fixture "Marked paper" day)
      _ <- send c "PUT" (paperUrl paper "/status") "{\"status\":\"toRead\"}"
      shelf c "library" >>= (`shouldSatisfy` has "Marked paper")
      ((.body) <$> send c "PUT" (paperUrl paper "/status") "{}") `shouldReturn` "{\"outcome\":\"left\"}"
      shelf c "library" >>= (`shouldNotSatisfy` has "Marked paper")
      queryText c "select count(*)::text from library_entries" `shouldReturn` "0"

    it "merges a user's entries when several copies of a paper merge into one" $ \c -> do
      _ <- shelf c "library"
      exec
        c
        "insert into papers (arxiv_id, s2_corpus_id, oa_work_id, title, abstract, authors, published_on) values ('2601.00001', 77, 'W1', 'Kept', 'x', '{}', '2026-01-01');\
        \ insert into papers (acl_id, s2_corpus_id, title, abstract, authors, published_on) values ('2026.acl-long.1', 77, 'Copy one', 'x', '{}', '2026-01-01');\
        \ insert into papers (acl_id, oa_work_id, title, abstract, authors, published_on) values ('2026.acl-long.2', 'W1', 'Copy two', 'x', '{}', '2026-01-01');\
        \ insert into library_entries (user_id, paper_id, status, starred)\
        \ select 1, id, case title when 'Kept' then 'to-read' when 'Copy one' then 'read' end, title = 'Copy two' from papers"
      exec c "insert into library_groups (user_id, name) values (1, 'Group'); insert into entry_groups select 1, id, 1 from papers where title = 'Copy two'"
      -- The kept version's PDF was removed; the copy's live one wins.
      exec c "insert into paper_files (user_id, paper_id, kind, sha256, size, source, deleted) select 1, id, 'pdf', case title when 'Kept' then 'removed' else 'live' end, 1, 'upload', title = 'Kept' from papers where title in ('Kept', 'Copy two')"
      _ <- runApp' c mergeDuplicates
      queryText c "select count(*) || ' ' || string_agg(e.status || ' ' || e.starred, ',') from library_entries e join papers p on p.id = e.paper_id where p.arxiv_id = '2601.00001'"
        `shouldReturn` "1 read true"
      queryText c "select p.title from entry_groups g join papers p on p.id = g.paper_id" `shouldReturn` "Kept"
      queryText c "select p.title || ' ' || f.sha256 || ' ' || f.deleted from paper_files f join papers p on p.id = f.paper_id" `shouldReturn` "Kept live false"

    it "groups papers in nested groups, shows a group with its subgroups, and deletes them together" $ \c -> do
      paper <- insertPaper c (fixture "Grouped paper" day)
      _ <- insertPaper c (fixture "Ungrouped paper" day)
      thesis <- newGroup c "Thesis" Nothing
      related <- newGroup c "Related work" (Just thesis)
      ((.body) <$> send c "POST" "/api/groups" ("{\"name\":\"Related work\",\"parent\":" <> thesis <> "}"))
        `shouldReturn` "{\"outcome\":\"refused\",\"reason\":\"There already is a group Related work there.\"}"
      get c alice "/api/groups" >>= (`shouldSatisfy` has "\"path\":[\"Thesis\",\"Related work\"]")

      _ <- send c "PUT" (paperUrl paper ("/groups/" <> related)) ""
      get c alice "/api/groups" >>= (`shouldSatisfy` has "\"name\":\"Thesis\",\"depth\":0,\"path\":[\"Thesis\"],\"papers\":1")
      byThesis <- shelf c ("library&group=" <> thesis)
      byThesis `shouldSatisfy` has "Grouped paper"
      byThesis `shouldNotSatisfy` has "Ungrouped paper"

      _ <- send c "DELETE" ("/api/groups/" <> thesis) ""
      queryText c "select count(*)::text from library_groups" `shouldReturn` "0"
      shelf c "library" >>= (`shouldNotSatisfy` has "Grouped paper")

    it "moves a group among and under others by dragging, but never below itself" $ \c -> do
      thesis <- newGroup c "Thesis" Nothing
      reading <- newGroup c "Reading group" Nothing
      _ <- newGroup c "Teaching" Nothing
      let place group = send c "PUT" ("/api/groups/" <> group <> "/place")
      _ <- place reading ("{\"parent\":" <> thesis <> ",\"position\":0}")
      _ <- place thesis "{\"position\":1}"
      queryText c "select string_agg(coalesce(p.name, '-') || '>' || g.name || '@' || g.position, ' ' order by g.name) from library_groups g left join library_groups p on p.id = g.parent_id"
        `shouldReturn` "Thesis>Reading group@0 ->Teaching@0 ->Thesis@1"
      place thesis ("{\"parent\":" <> reading <> ",\"position\":0}") >>= (`shouldSatisfy` has "\"outcome\":\"refused\"")

    it "exports the BibTeX of the library or a group, keeping each paper's citation key" $ \c -> do
      anthology <- insertPaper c (fixture "Second Workshop on Sign Language Processing" day) {aclId = Just "2026.wslp-1.1"}
      exec c ("update papers set acl_bibtex = '@inproceedings{singh-etal-2026-second,\n    month = oct\n}' where id = " <> showText anthology)
      preprint <- insertPaper c (fixture "Parsing with Grammars" day) {arxivId = Just "2601.08892", authors = ["Ada Lovelace"]}
      _ <- insertPaper c (fixture "Not in the library" day)
      forM_ [anthology, preprint] $ \paper -> send c "PUT" (paperUrl paper "/star") "{\"starred\":true}"

      library <- get c alice "/api/bibtex?starred"
      library `shouldSatisfy` has "@inproceedings{singh-etal-2026-second,\n    month = oct\n}"
      library `shouldSatisfy` has "@misc{lovelace-2026-parsing,"
      library `shouldSatisfy` has "eprint = {2601.08892}"
      library `shouldNotSatisfy` has "Not in the library"
      queryText c "select string_agg(key, ' ' order by key) from citation_keys" `shouldReturn` "lovelace-2026-parsing singh-etal-2026-second"

      thesis <- newGroup c "Thesis" Nothing
      _ <- send c "PUT" (paperUrl preprint ("/groups/" <> thesis)) ""
      byGroup <- get c alice ("/api/bibtex?shelf=library&group=" <> thesis)
      byGroup `shouldSatisfy` has "@misc{lovelace-2026-parsing,"
      byGroup `shouldNotSatisfy` has "singh-etal"

      exec c ("update papers set title = 'Grammars Revisited' where id = " <> showText preprint)
      _ <- send c "PUT" (paperUrl preprint "/star") "{\"starred\":false}"
      _ <- send c "DELETE" (paperUrl preprint ("/groups/" <> thesis)) ""
      queryText c ("select count(*)::text from library_entries where paper_id = " <> showText preprint) `shouldReturn` "0"
      _ <- send c "PUT" (paperUrl preprint "/star") "{\"starred\":true}"
      get c alice (paperUrl preprint "/bibtex") >>= (`shouldSatisfy` has "@misc{lovelace-2026-parsing,")

      waiting <- insertPaper c (fixture "Waiting for the Anthology" day) {aclId = Just "2026.acl-long.7"}
      _ <- send c "PUT" (paperUrl waiting "/star") "{\"starred\":true}"
      get c alice (paperUrl waiting "/bibtex") >>= (`shouldSatisfy` has "this key may still change")
      queryText c ("select count(*)::text from citation_keys where paper_id = " <> showText waiting) `shouldReturn` "0"
      (.status) <$> get c (Just "bob") (paperUrl preprint "/bibtex") `shouldReturn` 404

    it "imports a paper's PDF from its source, serves it under the paper's name, and replaces or removes it" $ \c -> do
      paper <- insertPaper c (fixture "Hierarchical Low-Rank Reparameterization" day) {arxivId = Just "2610.37068", aclId = Just "2026.trustnlp-main.4", authors = ["Ada Lovelace"]}
      let url suffix = paperUrl paper ("/pdf" <> suffix)
      _ <- send c "POST" (url "/import") ""
      opened <- get c alice (url "")
      opened.body `shouldBe` "%PDF-1.7 Anthology 2026.trustnlp-main.4"
      header "Content-Type" opened `shouldBe` Just "application/pdf"
      header "Content-Disposition" opened `shouldSatisfy` maybe False (Text.isInfixOf "filename=\"lovelace-2026-hierarchical - Hierarchical Low-Rank Reparameterization.pdf\"")
      -- Opening it reads the key the paper would get, without giving it out.
      queryText c "select count(*)::text from citation_keys" `shouldReturn` "0"
      shelf c "library" >>= (`shouldSatisfy` has "Hierarchical Low-Rank Reparameterization")

      imported <- queryText c "select revision::text from paper_files"
      _ <- putBytes c alice (url "") "%PDF-1.7 my annotated copy"
      ((.body) <$> get c alice (url "")) `shouldReturn` "%PDF-1.7 my annotated copy"
      ((.body) <$> putBytes c alice (url "") "<html>not a pdf</html>") `shouldReturn` "{\"outcome\":\"refused\",\"reason\":\"That isn't a PDF.\"}"
      queryText c ("select source || ' ' || (revision > " <> imported <> ") || ' ' || deleted from paper_files") `shouldReturn` "upload true false"

      stored <- listStoredPaths c.env.envPdfDir
      forM_ stored removeFile
      (.status) <$> get c alice (url "") `shouldReturn` 404

      ((.body) <$> send c "DELETE" (url "") "") `shouldReturn` "{\"outcome\":\"left\"}"
      (.status) <$> get c alice (url "") `shouldReturn` 404
      queryText c "select deleted::text from paper_files" `shouldReturn` "true"
      queryText c "select count(*)::text from library_entries" `shouldReturn` "0"
      (.status) <$> get c (Just "bob") (url "") `shouldReturn` 404

      preprint <- insertPaper c (fixture "Only on arXiv" day) {arxivId = Just "2601.08892"}
      _ <- send c "POST" (paperUrl preprint "/pdf/import") ""
      queryText c ("select source || ' ' || detail from paper_files where paper_id = " <> showText preprint) `shouldReturn` "arxiv 2601.08892v2.pdf"

      both <- insertPaper c (fixture "Anthology unavailable" day) {arxivId = Just "2602.00001", aclId = Just "2026.unavailable-1.1"}
      _ <- send c "POST" (paperUrl both "/pdf/import") ""
      queryText c ("select source from paper_files where paper_id = " <> showText both) `shouldReturn` "arxiv"

      putBytes c alice "/api/papers/999999/pdf" "%PDF-1.7 for nothing" >>= (`shouldSatisfy` has "\"outcome\":\"refused\"")

    it "deletes stored files no PDF refers to any more, but only once they are an hour old" $ \c -> do
      paper <- insertPaper c (fixture "Replaced twice" day)
      let url = paperUrl paper "/pdf"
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
      again <- Citadel.Files.store dir Citadel.Files.Pdf "%PDF-1.7 first"

      runApp' c cleanUpFiles
      remaining <- listStoredPaths dir
      map takeFileName remaining `shouldSatisfy` (\names -> length names == 3 && "00fresh.pdf" `elem` names && Text.unpack again <> ".pdf" `elem` names)
      ((.body) <$> get c alice url) `shouldReturn` "%PDF-1.7 second"

    it "keeps what a reMarkable recorded on a paper's PDF, sent with the device's token" $ \c -> do
      paper <- insertPaper c (fixture "Mobile robot programming using natural language" day)
      _ <- putBytes c alice (paperUrl paper "/pdf") "%PDF-1.7 the original"
      pdfHash <- queryText c "select sha256 from paper_files where kind = 'pdf'"
      created <- sendJson c alice "POST" "/api/tokens" (fields [("name", "reMarkable")])
      let token = fromMaybe (error "no token") (decode (LBS.fromStrict (encodeUtf8 created.body)) >>= parseMaybe (withObject "token" (.: "token")))
          url hash = paperUrl paper ("/remarkable?pdf=" <> hash)
      bundle <- LBS.readFile "../services/renderer/fixtures/remarkable.rmdoc"

      putBytesWithToken c token (url pdfHash) bundle >>= (`shouldSatisfy` has "\"outcome\":\"changed\"")
      queryText c "select source || ' ' || annotates || ' ' || size from paper_files where kind = 'remarkable'"
        `shouldReturn` ("remarkable " <> pdfHash <> " " <> showText (LBS.length bundle))
      ((.body) <$> get c alice (paperUrl paper "/pdf")) `shouldReturn` "%PDF-1.7 the original"

      synced <- queryText c "select max(revision)::text from library_changes"
      runApp' c renderAnnotations
      ((.body) <$> get c alice (paperUrl paper "/pdf")) `shouldReturn` "%PDF-1.7 annotated"
      ((.body) <$> withToken c Nothing token (paperUrl paper "/pdf/original")) `shouldReturn` "%PDF-1.7 the original"
      rendered <- queryText c "select rendered from paper_files where kind = 'remarkable'"
      get c alice ("/api/sync?since=" <> synced) >>= (`shouldSatisfy` has ("\"pdf\":\"" <> rendered <> "\""))

      runApp' c extractTexts
      bundleHash <- queryText c "select sha256 from paper_files where kind = 'remarkable'"
      queryText c ("select count(*)::text from file_texts where sha256 = '" <> bundleHash <> "'") `shouldReturn` "0"

      hourAgo <- addUTCTime (-7200) <$> getCurrentTime
      listStoredPaths c.env.envPdfDir >>= mapM_ (`setModificationTime` hourAgo)
      runApp' c cleanUpFiles
      map takeExtension <$> listStoredPaths c.env.envPdfDir >>= (`shouldMatchList` [".pdf", ".pdf", ".zip"])

      ((.body) <$> putBytesWithToken c token (url pdfHash) "%PDF-1.7 not a bundle")
        `shouldReturn` "{\"outcome\":\"refused\",\"reason\":\"Those aren't a reMarkable document's files.\"}"
      ((.body) <$> putBytesWithToken c token (url "abc") bundle)
        `shouldReturn` "{\"outcome\":\"refused\",\"reason\":\"The PDF they were made on must be named by its SHA-256.\"}"
      putBytesWithToken c token ("/api/papers/999999/remarkable?pdf=" <> pdfHash) bundle >>= (`shouldSatisfy` has "There is no such paper.")

      -- A replaced PDF is served as it is: the strokes were drawn on the one before.
      _ <- putBytes c alice (paperUrl paper "/pdf") "%PDF-1.7 unreadable for the renderer"
      ((.body) <$> get c alice (paperUrl paper "/pdf")) `shouldReturn` "%PDF-1.7 unreadable for the renderer"
      replaced <- queryText c "select sha256 from paper_files where kind = 'pdf'"
      _ <- putBytesWithToken c token (url replaced) bundle
      runApp' c renderAnnotations
      queryText c "select (rendered is null) || ' ' || render_failed from paper_files where kind = 'remarkable'" `shouldReturn` "true true"
      ((.body) <$> get c alice (paperUrl paper "/pdf")) `shouldReturn` "%PDF-1.7 unreadable for the renderer"
  where
    day = fromGregorian 2026 3 1

alice :: Maybe Text
alice = Just "alice"

paperUrl :: Int64 -> Text -> Text
paperUrl paper suffix = "/api/papers/" <> showText paper <> suffix

send :: Citadel -> Text -> Text -> Text -> IO Response
send c verb path body = sendJson c alice verb path (LBS.fromStrict (encodeUtf8 body))

shelf :: Citadel -> Text -> IO Response
shelf c name = get c alice ("/api/papers?shelf=" <> name)

newGroup :: Citadel -> Text -> Maybe Text -> IO Text
newGroup c name parent = do
  _ <- send c "POST" "/api/groups" ("{\"name\":\"" <> name <> "\"" <> foldMap (",\"parent\":" <>) parent <> "}")
  queryText c ("select id::text from library_groups where name = " <> lit name)

listStoredPaths :: FilePath -> IO [FilePath]
listStoredPaths dir = do
  shards <- listDirectory dir
  concat <$> mapM (\shard -> map ((dir </> shard) </>) <$> listDirectory (dir </> shard)) shards
