module Citadel.Domain.ImportSpec (spec) where

import Citadel.Domain.AclId (aclIdText)
import Citadel.Domain.ArxivId (arxivIdText)
import Citadel.Domain.BibFile (BibEntry (..), Item (..), jabrefGroups, parseBibFile)
import Citadel.Domain.Import (ImportedPaper (..), importedPaper, mergeInto)
import Citadel.Domain.Library (ReadStatus (..))
import Data.Maybe (mapMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Test.Hspec

spec :: Spec
spec = do
  describe "parseBibFile" $ do
    it "reads entries as written, skips strings and preambles, keeps comments, and reports what it can't read" $ do
      let items = parseBibFile "% Encoding: UTF-8\n@string{acl = \"ACL\"}\n@article{a,\n  title = {A},\n  year = 2020\n}\n@misc{broken, title = {B\n@comment{jabref-meta: databaseType:bibtex;}\n"
      [e.written | Entry e <- items] `shouldBe` ["@article{a,\n  title = {A},\n  year = 2020\n}"]
      [c | Comment c <- items] `shouldBe` ["jabref-meta: databaseType:bibtex;"]
      length [u | Unreadable u <- items] `shouldBe` 1

    it "reads entries in parentheses and macros with underscores and dashes" $
      [e.key | Entry e <- parseBibFile "@article(a, title = {A}, publisher = acl_pub, month = conf-x)"] `shouldBe` ["a"]

    it "reads JabRef's group tree" $
      jabrefGroups "jabref-meta: grouping:\n0 AllEntriesGroup:;\n1 StaticGroup:Thesis\\;0\\;1\\;0x8a8a8aff\\;\\;\\;;\n2 StaticGroup:Related work\\;0\\;1\\;\\;\\;\\;;\n1 StaticGroup:Reading group\\;0\\;1\\;\\;\\;\\;;\n"
        `shouldBe` [(1, "Thesis"), (2, "Related work"), (1, "Reading group")]

  describe "importedPaper" $ do
    let imported :: Text -> [ImportedPaper]
        imported = mapMaybe importedPaper . (\items -> [e | Entry e <- items]) . parseBibFile
        ids p = (aclIdText <$> p.aclId, arxivIdText <$> p.arxivId, p.doi)

    it "recognises Anthology papers by their link or ACL DOI" $
      map
        ids
        ( imported
            "@inproceedings{a, title = {T}, year = 2024, url = {https://aclanthology.org/2024.acl-long.12/}}\n\
            \@inproceedings{b, title = {T}, year = 2024, doi = {10.18653/v1/2024.acl-short.3}}"
        )
        `shouldBe` [(Just "2024.acl-long.12", Nothing, Nothing), (Just "2024.acl-short.3", Nothing, Just "10.18653/v1/2024.acl-short.3")]

    it "recognises preprints by their eprint, link, arXiv DOI or mention, without the version" $
      map
        ids
        ( imported
            "@misc{a, title = {T}, year = 2026, eprint = {2601.08892}, archivePrefix = {arXiv}}\n\
            \@misc{b, title = {T}, year = 2026, url = {https://arxiv.org/abs/2601.08892v3}}\n\
            \@misc{c, title = {T}, year = 2026, doi = {10.48550/arXiv.2601.08892}}\n\
            \@article{d, title = {T}, year = 2026, journal = {arXiv preprint arXiv:2601.08892}}"
        )
        `shouldBe` [ (Nothing, Just "2601.08892", Nothing),
                     (Nothing, Just "2601.08892", Nothing),
                     (Nothing, Just "2601.08892", Just "10.48550/arxiv.2601.08892"),
                     (Nothing, Just "2601.08892", Nothing)
                   ]

    it "takes DOIs in lower case, also from a doi.org link, and nothing from titles" $
      map ids (imported "@article{a, title = {Parsing 2601.08892}, year = 2020, url = {https://doi.org/10.1145/ABC_1}}")
        `shouldBe` [(Nothing, Nothing, Just "10.1145/abc_1")]

    it "reads the paper and JabRef's marks" $ do
      case imported "@article{lovelace2020,\n  title = {On {BERT}},\n  author = {Lovelace, Ada and Hopper, Grace},\n  year = {2020}, month = mar,\n  readstatus = {skimmed}, groups = {Thesis, Reading group},\n  comment = {Compare with section 3}\n}" of
        [p] -> do
          (p.key, p.title, p.authors, p.status, p.groups, p.note)
            `shouldBe` ("lovelace2020", "On BERT", ["Ada Lovelace", "Grace Hopper"], Just HaveRead, ["Thesis", "Reading group"], Just "Compare with section 3")
          Text.take 4 (Text.pack (show p.publishedOn)) `shouldBe` "2020"
        other -> expectationFailure (show other)

    it "stars entries JabRef ranks with four or five stars, and leaves out file links" $ do
      let ranked = imported "@misc{a, title = {T}, year = 2020, ranking = {rank5}, file = {:/home/me/a.pdf:PDF}}\n@misc{b, title = {T}, year = 2020, ranking = {rank2}}"
      map (.starred) ranked `shouldBe` [True, False]
      map (Text.isInfixOf "file") (map (.written) ranked) `shouldBe` [False, False]

    it "merges papers one entry points to into the arXiv one, and nothing without one" $
      map mergeInto [[(1, False, True), (2, True, False)], [(3, False, True), (4, False, False)], [(5, True, False), (6, True, False)], []]
        `shouldBe` [Just (2, [1]), Just (3, []), Just (5, []), Nothing]

    it "keeps old Anthology ids from DOIs in their case" $
      map (\p -> aclIdText <$> p.aclId) (imported "@inproceedings{a, title = {T}, year = 2019, doi = {10.18653/v1/P19-1001}}")
        `shouldBe` [Just "P19-1001"]

    it "skips entries without a title or a year" $
      imported "@misc{a, title = {No year}}\n@misc{b, year = 2020}" `shouldBe` []
