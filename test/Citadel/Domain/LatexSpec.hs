module Citadel.Domain.LatexSpec (spec) where

import Citadel.Domain.Latex (fromLatex)
import Test.Hspec

spec :: Spec
spec = describe "fromLatex" $ do
  it "turns accent commands into composed characters" $
    map fromLatex ["{\\v{Z}}elezn{\\'y}", "Tom{\\'a}{\\v{s}}", "Anota{\\c{c}}{\\~a}o", "Jornal{\\'\\i}sticos", "M{\\\"u}ller"]
      `shouldBe` ["Železný", "Tomáš", "Anotação", "Jornalísticos", "Müller"]

  it "keeps the content of formatting commands and drops braces and math delimiters" $
    fromLatex "{S}chema{S}cope: \\textit{join-hop} depth of $k$ at 40\\% in {LLM}s"
      `shouldBe` "SchemaScope: join-hop depth of k at 40% in LLMs"

  it "converts dashes, non-breaking spaces and quotes" $
    fromLatex "EMNLP{~}2026, pages 1--10 ``quoted''"
      `shouldBe` "EMNLP 2026, pages 1–10 “quoted”"

  it "knows special letters" $
    map fromLatex ["Stra{\\ss}e", "{\\L}{\\'o}d{\\'z}", "{\\o}"] `shouldBe` ["Straße", "Łódź", "ø"]
