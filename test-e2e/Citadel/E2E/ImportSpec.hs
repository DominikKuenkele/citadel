module Citadel.E2E.ImportSpec (spec) where

import Citadel.E2E.Harness
import Data.Aeson (encode, object, (.=))
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (fromGregorian)
import Test.Hspec

spec :: Spec
spec = joined >> imported

joined :: Spec
joined = around withCitadel $
  describe "importing BibTeX" $
    it "joins entries to papers by identifier, adds the rest as new papers, and keeps JabRef's groups and marks" $ \c -> do
      known <- insertPaper c (fixture "Second Workshop on Sign Language Processing" day) {aclId = Just "2026.wslp-1.1"}
      -- A preprint and its Anthology version, not merged yet.
      preprint <- insertPaper c (fixture "Hierarchical Low-Rank Reparameterization" day) {arxivId = Just "2610.37068"}
      _ <- insertPaper c (fixture "Hierarchical Low-Rank Reparameterization (Anthology)" day) {aclId = Just "2026.trustnlp-main.4"}
      _ <- sendJson c alice "POST" "/api/groups" "{\"name\":\"Inbox\"}"
      inbox <- queryText c "select id::text from library_groups"

      summary <- sendJson c alice "POST" "/api/import" (encode (object ["bibtex" .= jabrefLibrary, "group" .= (read (Text.unpack inbox) :: Int)]))
      summary.body
        `shouldBe` "{\"outcome\":\"done\",\"matched\":2,\"created\":3,\"withoutIdentifier\":1,\"unreadable\":[\"@misc{broken, title = {Never closed\"]}"

      -- JabRef's tree below the open group, the papers in their groups, and JabRef's marks.
      queryText c "select string_agg(coalesce(p.name, '-') || '>' || g.name, ' ' order by g.id) from library_groups g left join library_groups p on p.id = g.parent_id"
        `shouldReturn` "->Inbox Inbox>Thesis Thesis>Related work"
      let entryOf paper = queryText c ("select e.status || ' ' || e.note || ' ' || g.name from library_entries e join entry_groups eg using (user_id, paper_id) join library_groups g on g.id = eg.group_id where e.paper_id = " <> paper)
      entryOf (showText known) `shouldReturn` "read Compare with section 3 Related work"
      queryText c "select string_agg(title || ':' || imported, ' ' order by title) from papers"
        `shouldReturn` "A Preprint:true Handwritten Notes:true Hierarchical Low-Rank Reparameterization:false Journal Article:true Second Workshop on Sign Language Processing:false"
      -- The entry named both versions, so they are one paper now, starred from its ranking.
      queryText c ("select acl_id || ' ' || e.starred from papers p join library_entries e on e.paper_id = p.id where p.id = " <> showText preprint)
        `shouldReturn` "2026.trustnlp-main.4 true"
      merged <- get c alice ("/api/papers/" <> showText preprint <> "/bibtex")
      merged `shouldSatisfy` has "@inproceedings{chen2026,"
      merged `shouldNotSatisfy` has "file ="
      queryText c "select count(*)::text from entry_groups eg join library_groups g on g.id = eg.group_id where g.name = 'Inbox'" `shouldReturn` "4"

      -- The user's own entry and key are what they cite with.
      cited <- get c alice ("/api/papers/" <> showText known <> "/bibtex")
      cited.body `shouldBe` "@inproceedings{singh2026,\n  title = {Second Workshop on Sign Language Processing},\n  year = 2026,\n  url = {https://aclanthology.org/2026.wslp-1.1/},\n  readstatus = {read},\n  groups = {Related work},\n  comment = {Compare with section 3}\n}"

      -- Papers only an import knows show for those who have them, not for everyone.
      alices <- get c alice "/api/papers"
      alices `shouldSatisfy` has "Journal Article"
      alices `shouldSatisfy` has "Cognitive Science"
      bobs <- get c (Just "bob") "/api/papers"
      bobs `shouldNotSatisfy` has "Journal Article"
      bobs `shouldSatisfy` has "Second Workshop on Sign Language Processing"
  where
    alice = Just "alice"
    day = fromGregorian 2026 3 1

imported :: Spec
imported = around withCitadel $
  it "puts entries no group takes into a group Imported, which takes them out again when deleted" $ \c -> do
    _ <- sendJson c alice "POST" "/api/import" (encode (object ["bibtex" .= ("@misc{notes1999,\n  title = {Handwritten Notes},\n  year = 1999\n}" :: Text)]))
    queryText c "select string_agg(name, ' ') from library_groups" `shouldReturn` "Imported"
    get c alice "/api/papers?shelf=library" >>= (`shouldSatisfy` has "Handwritten Notes")
    group <- queryText c "select id::text from library_groups"
    _ <- sendJson c alice "DELETE" ("/api/groups/" <> group) ""
    get c alice "/api/papers?shelf=library" >>= (`shouldNotSatisfy` has "Handwritten Notes")
  where
    alice = Just "alice"

jabrefLibrary :: Text
jabrefLibrary =
  "% Encoding: UTF-8\n\
  \@inproceedings{singh2026,\n  title = {Second Workshop on Sign Language Processing},\n  year = 2026,\n  url = {https://aclanthology.org/2026.wslp-1.1/},\n  readstatus = {read},\n  groups = {Related work},\n  comment = {Compare with section 3}\n}\n\
  \@misc{preprint2026,\n  title = {A Preprint},\n  author = {Lovelace, Ada},\n  year = 2026,\n  eprint = {2601.00001v2},\n  archivePrefix = {arXiv},\n  abstract = {We show something.}\n}\n\
  \@article{journal2020,\n  title = {Journal Article},\n  journal = {Cognitive Science},\n  year = 2020,\n  doi = {10.1016/J.COGSCI.2020.1}\n}\n\
  \@book{notes1999,\n  title = {Handwritten Notes},\n  year = 1999\n}\n\
  \@inproceedings{chen2026,\n  title = {Hierarchical Low-Rank Reparameterization},\n  year = 2026,\n  eprint = {2610.37068},\n  archivePrefix = {arXiv},\n  url = {https://aclanthology.org/2026.trustnlp-main.4/},\n  ranking = {rank5},\n  file = {:papers/chen2026.pdf:PDF}\n}\n\
  \@misc{broken, title = {Never closed\n\
  \@comment{jabref-meta: grouping:\n0 AllEntriesGroup:;\n1 StaticGroup:Thesis\\;0\\;1\\;0x8a8a8aff\\;\\;\\;;\n2 StaticGroup:Related work\\;0\\;1\\;\\;\\;\\;;\n}\n"
