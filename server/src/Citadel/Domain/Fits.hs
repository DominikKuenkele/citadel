module Citadel.Domain.Fits (Fits, fromList, fitOf, size, toList) where

import Data.Int (Int64)
import Data.List (sortOn)
import Data.Maybe (fromMaybe)
import Data.Vector.Unboxed (Vector)
import Data.Vector.Unboxed qualified as Vector

-- A missing negative is NaN, since similarities can be negative.
data Fits = Fits
  { ids :: !(Vector Int64),
    positives :: !(Vector Double),
    negatives :: !(Vector Double)
  }

fromList :: [(Int64, Double, Maybe Double)] -> Fits
fromList rows =
  Fits
    { ids = Vector.fromListN n [i | (i, _, _) <- sorted],
      positives = Vector.fromListN n [p | (_, p, _) <- sorted],
      negatives = Vector.fromListN n [fromMaybe (0 / 0) m | (_, _, m) <- sorted]
    }
  where
    sorted = sortOn (\(i, _, _) -> i) rows
    n = length sorted

fitOf :: Int64 -> Fits -> Maybe (Double, Maybe Double)
fitOf paperId f = at f <$> go 0 (Vector.length f.ids)
  where
    go lo hi
      | lo >= hi = Nothing
      | otherwise =
          let mid = (lo + hi) `div` 2
           in case compare (f.ids Vector.! mid) paperId of
                LT -> go (mid + 1) hi
                GT -> go lo mid
                EQ -> Just mid

size :: Fits -> Int
size f = Vector.length f.ids

toList :: Fits -> [(Int64, Double, Maybe Double)]
toList f = [(f.ids Vector.! i, p, n) | i <- [0 .. size f - 1], let (p, n) = at f i]

at :: Fits -> Int -> (Double, Maybe Double)
at f i =
  let negative = f.negatives Vector.! i
   in (f.positives Vector.! i, if isNaN negative then Nothing else Just negative)
