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

  it "turns scripts in math into Unicode ones where every character has one" $
    map fromLatex ["FAC$^2$E", "$A^2R^2$: images", "T$^{3}$-S2S", "Meta-X$_{NLG}$", "$n^{C}$-Sparse", "x$_{i+1}$", "a snake_case url and x^2 outside math"]
      `shouldBe` ["FAC²E", "A²R²: images", "T³-S2S", "Meta-X_NLG", "n^C-Sparse", "xᵢ₊₁", "a snake_case url and x^2 outside math"]
