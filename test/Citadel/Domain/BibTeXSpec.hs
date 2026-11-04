module Citadel.Domain.BibTeXSpec (spec) where

import Citadel.Domain.BibTeX (CitedPaper (..), Source (..), entryFor, keyCandidates, settled, sourceOf, uniqueKey)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as Text
import Test.Hspec

spec :: Spec
spec = do
  let arxiv authors title = FromArxiv {arxivId = "2601.08892", title, authors, year = 2026}
      key authors title = uniqueKey Set.empty (keyCandidates (arxiv authors title))

  describe "citation keys" $ do
    it "follow the Anthology's style for one, two and more authors" $
      map
        (`key` "Parsing with Grammars")
        [["Ada Lovelace"], ["Ada Lovelace", "Grace Hopper"], ["Ada Lovelace", "Grace Hopper", "Alan Turing"], []]
        `shouldBe` ["lovelace-2026-parsing", "lovelace-hopper-2026-parsing", "lovelace-etal-2026-parsing", "anonymous-2026-parsing"]

    it "spell names and words in plain letters and skip words that say nothing" $
      key ["Dominik Künkele", "Łukasz Øster"] "The Self-Attention of Straße" `shouldBe` "kunkele-oster-2026-self"

    it "take the Anthology's own key for its papers" $
      keyCandidates (FromAnthology "@inproceedings{singh-etal-2026-second,\n    title = \"T\"\n}") `shouldBe` ["singh-etal-2026-second"]

    it "add title words, then a number, until the key is the user's only one with it" $ do
      let candidates = keyCandidates (arxiv ["Ada Lovelace"] "Parsing Grammars")
          taken = Set.fromList ["lovelace-2026-parsing"]
      uniqueKey taken candidates `shouldBe` "lovelace-2026-parsing-grammars"
      uniqueKey (Set.insert "lovelace-2026-parsing-grammars" taken) candidates `shouldBe` "lovelace-2026-parsing-grammars-2"

  describe "sources" $ do
    let paper aclId aclBibtex arxivId = CitedPaper {importedBibtex = Nothing, aclId, aclBibtex, arxivId, title = "T", authors = [], year = 2026, venue = Nothing, doi = Nothing}
        kind = \case
          FromImport _ -> "import" :: Text
          FromAnthology _ -> "anthology"
          FromArxiv {} -> "arxiv"
          FromOwnData {} -> "own"

    it "prefer the user's imported entry, then the Anthology's, then arXiv's form, then Citadel's own data" $
      map (kind . sourceOf) [(paper Nothing (Just "@a{k,\n}") Nothing) {importedBibtex = Just "@article{mine,\n}"}, paper Nothing (Just "@a{k,\n}") (Just "2601.08892"), paper Nothing Nothing (Just "2601.08892"), paper Nothing Nothing Nothing]
        `shouldBe` ["import", "anthology", "arxiv", "own"]

    it "only settle a key once an Anthology paper's own entry is there" $
      map settled [paper Nothing Nothing Nothing, paper (Just "2026.acl-long.1") Nothing Nothing, paper (Just "2026.acl-long.1") (Just "@a{k,\n}") Nothing]
        `shouldBe` [True, False, True]

  describe "entries" $ do
    it "give the Anthology's entry under the paper's key" $
      entryFor "singh-etal-2026-second-2" (FromAnthology "@inproceedings{singh-etal-2026-second,\n    month = oct\n}")
        `shouldBe` "@inproceedings{singh-etal-2026-second-2,\n    month = oct\n}"

    it "cite preprints the way arXiv does, with LaTeX's reserved characters escaped" $
      entryFor "k" (arxiv ["Ada Lovelace", "Grace Hopper"] "Q&A at 100% on R_1")
        `shouldBe` entry
          [ "@misc{k,",
            "    title = {Q\\&A at 100\\% on R\\_1},",
            "    author = {Ada Lovelace and Grace Hopper},",
            "    year = {2026},",
            "    eprint = {2601.08892},",
            "    archivePrefix = {arXiv},",
            "    url = {https://arxiv.org/abs/2601.08892}",
            "}"
          ]

    it "mark entries built from Citadel's own data, drop braces that don't pair up, and keep DOIs as they are" $
      entryFor "k" FromOwnData {title = "A {broken title", authors = ["Ada Lovelace"], year = 2025, venue = Just "Interspeech", doi = Just "10.1145/foo_bar"}
        `shouldBe` entry
          [ "% Built by Citadel from what it knows of the paper; check it before citing.",
            "@misc{k,",
            "    title = {A broken title},",
            "    author = {Ada Lovelace},",
            "    year = {2025},",
            "    note = {Interspeech},",
            "    doi = {10.1145/foo_bar}",
            "}"
          ]
  where
    entry :: [Text] -> Text
    entry = Text.intercalate "\n"
