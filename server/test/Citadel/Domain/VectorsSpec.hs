module Citadel.Domain.VectorsSpec (spec) where

import Citadel.Domain.Vectors
import Data.Vector.Unboxed qualified as Vector
import Test.Hspec

spec :: Spec
spec = do
  describe "nearest" $ do
    it "finds the closest vectors of the model, closest first, among the papers wanted" $
      map fst (nearest 2 (/= 4) "m" (vec [1, 0]) stored) `shouldBe` [1, 2]

    it "compares by direction, not length" $
      map snd (nearest 1 (const True) "m" (vec [3, 0]) stored) `shouldSatisfy` all (\s -> abs (s - 1) < 1e-6)

    it "ignores vectors of another model" $
      map fst (nearest 10 (const True) "other" (vec [1, 0]) stored) `shouldBe` [5]

  describe "update" $ do
    it "replaces changed vectors and drops removed ones" $
      map fst (nearest 10 (const True) "m" (vec [0, 1]) (update [embedding 1 [0, 1]] [3] stored)) `shouldBe` [1, 2, 4]

    it "spreads many vectors over segments and still finds each" $
      let many = fromList [embedding i [fromIntegral i, 1] | i <- [1 .. 10000]]
       in (size many, map fst (nearest 1 (== 5000) "m" (vec [5000, 1]) many)) `shouldBe` (10000, [5000])
  where
    stored = fromList [embedding 1 [10, 0], embedding 2 [1, 1], embedding 3 [-1, 0], embedding 4 [1, 0], (embedding 5 [1, 0]) {model = "other"}]
    embedding paperId xs = Embedding {paperId, model = "m", vector = vec xs}
    vec = Vector.fromList
