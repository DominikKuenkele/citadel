module Citadel.Domain.PdfSpec (spec) where

import Citadel.Domain.AclId (parseAclId)
import Citadel.Domain.ArxivId (parseArxivId)
import Citadel.Domain.Pdf (PdfSource (..), importFrom, looksLikePdf, pdfFileName)
import Data.Text qualified as Text
import Test.Hspec

spec :: Spec
spec = do
  describe "pdfFileName" $ do
    it "names a PDF by key and title, with what file systems don't allow replaced" $
      pdfFileName "bender-koller-2020-climbing" "Climbing towards NLU: On Meaning, Form, and Understanding"
        `shouldBe` "bender-koller-2020-climbing - Climbing towards NLU_ On Meaning, Form, and Understanding.pdf"

    it "cuts long titles so the name stays within 150 characters" $ do
      let name = pdfFileName "smith-etal-2026-long" (Text.replicate 40 "word ")
      Text.length name `shouldSatisfy` (<= 150)
      name `shouldSatisfy` Text.isSuffixOf "….pdf"

  it "imports from the Anthology before arXiv" $
    map fst (importFrom (parseAclId "2026.trustnlp-main.4") (parseArxivId "2610.37068")) `shouldBe` [AnthologyPdf, ArxivPdf]

  it "takes only what starts like a PDF" $
    map looksLikePdf ["%PDF-1.7 ...", "<html>Not found</html>"] `shouldBe` [True, False]
