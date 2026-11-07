module Citadel.Domain.LibrarySpec (spec) where

import Citadel.Domain.Library (Group (..), canMoveUnder, groupCounts, groupPath, groupTree, placeAt, withSubgroups)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Test.Hspec

spec :: Spec
spec = do
  describe "group counts" $
    it "counts a group's subgroups too, and a paper in several of them once" $ do
      let groups = [Group 1 Nothing "Thesis" 0, Group 2 (Just 1) "Related work" 0, Group 3 Nothing "Empty" 1]
      Map.toList (groupCounts groups [(1, 10), (2, 10), (2, 11)]) `shouldBe` [(1, 2), (2, 2), (3, 0)]

  -- Thesis > Related work > Parsing, and Reading group beside Thesis.
  let groups =
        [ Group {groupId = 3, parentId = Just 2, name = "Parsing", position = 0},
          Group {groupId = 1, parentId = Nothing, name = "Thesis", position = 0},
          Group {groupId = 2, parentId = Just 1, name = "Related work", position = 0},
          Group {groupId = 4, parentId = Nothing, name = "Reading group", position = 1}
        ]

  it "takes a group's subgroups at every depth along, but not its siblings" $
    (withSubgroups groups 1, withSubgroups groups 3) `shouldBe` (Set.fromList [1, 2, 3], Set.fromList [3])

  it "lets a group move anywhere except below itself" $
    map (canMoveUnder groups 1) [Nothing, Just 4, Just 1, Just 3] `shouldBe` [True, True, False, False]

  it "lists the tree parents first, siblings in their order, with their depth" $
    [(depth, g.name) | (depth, g) <- groupTree groups]
      `shouldBe` [(0, "Thesis"), (1, "Related work"), (2, "Parsing"), (0, "Reading group")]

  it "renumbers the siblings a group is dropped among, wherever it came from" $ do
    placeAt groups 4 Nothing 0 `shouldBe` [(4, 0), (1, 1)]
    placeAt groups 3 (Just 1) 1 `shouldBe` [(2, 0), (3, 1)]
    placeAt groups 2 Nothing 9 `shouldBe` [(1, 0), (4, 1), (2, 2)]

  it "names a group by its path from the top" $
    groupPath groups 3 `shouldBe` ["Thesis", "Related work", "Parsing"]
