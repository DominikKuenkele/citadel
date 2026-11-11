{-# LANGUAGE BangPatterns #-}

-- Every paper's vector kept in memory, so that searching by meaning and finding similar
-- papers compare them all exactly without reading the table. Stored normalized, so the
-- cosine similarity is a dot product, in segments of fixed size: a new or changed vector
-- copies only its segment, not all of them.
module Citadel.Domain.Vectors
  ( Embedding (..),
    Vectors,
    empty,
    fromList,
    update,
    size,
    vectorOf,
    nearest,
  )
where

import Data.Int (Int32, Int64)
import Data.IntMap.Strict (IntMap)
import Data.IntMap.Strict qualified as IntMap
import Data.List (sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Ord (Down (..))
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Vector qualified as Boxed
import Data.Vector.Unboxed (Vector)
import Data.Vector.Unboxed qualified as Vector
import GHC.Conc (par, pseq)

data Embedding = Embedding
  { paperId :: !Int64,
    model :: !Text,
    vector :: !(Vector Float)
  }
  deriving stock (Eq, Show)

data Segment = Segment
  { ids :: !(Vector Int64),
    models :: !(Vector Int32),
    floats :: !(Vector Float)
  }

data Vectors = Vectors
  { dimensions :: !Int,
    segments :: !(Boxed.Vector Segment),
    slots :: !(IntMap (Int, Int)),
    modelIndex :: !(Map Text Int32)
  }

segmentSize :: Int
segmentSize = 4096

empty :: Vectors
empty = Vectors {dimensions = 0, segments = Boxed.empty, slots = IntMap.empty, modelIndex = Map.empty}

fromList :: [Embedding] -> Vectors
fromList es = update es [] empty

size :: Vectors -> Int
size v = IntMap.size v.slots

update :: [Embedding] -> [Int64] -> Vectors -> Vectors
update [] [] v = v
update changed removed v0 =
  appended {segments = Boxed.imap rewrite appended.segments}
  where
    dims = if v0.dimensions > 0 then v0.dimensions else maybe 0 (Vector.length . (.vector)) (safeHead changed)
    latest = Map.fromList [(e.paperId, e) | e <- changed, dims > 0, Vector.length e.vector == dims]
    gone = Set.fromList removed
    usable = [e | e <- Map.elems latest, not (Set.member e.paperId gone)]
    added = Set.toList (Set.fromList (map (.model) usable) `Set.difference` Map.keysSet v0.modelIndex)
    modelIndex = Map.union v0.modelIndex (Map.fromList (zip added [fromIntegral (Map.size v0.modelIndex) ..]))
    stored e = IntMap.lookup (fromIntegral e.paperId) v0.slots
    replaced = [(slot, e) | e <- usable, Just slot <- [stored e]]
    new = [e | e <- usable, Nothing <- [stored e]]

    removedSlots = IntMap.fromListWith (<>) [(s, [i]) | p <- removed, Just (s, i) <- [IntMap.lookup (fromIntegral p) v0.slots]]
    replacedSlots = IntMap.fromListWith (<>) [(s, [(i, e)]) | ((s, i), e) <- replaced]
    rewrite s seg
      | Nothing <- IntMap.lookup s removedSlots, Nothing <- IntMap.lookup s replacedSlots = seg
      | otherwise =
          let gones = IntMap.findWithDefault [] s removedSlots
              repl = IntMap.findWithDefault [] s replacedSlots
           in Segment
                { ids = seg.ids Vector.// ([(i, -1) | i <- gones] <> [(i, e.paperId) | (i, e) <- repl]),
                  models = seg.models Vector.// [(i, modelIndex Map.! e.model) | (i, e) <- repl],
                  floats =
                    if null repl
                      then seg.floats
                      else Vector.update_ seg.floats (Vector.concat [Vector.enumFromN (i * dims) dims | (i, _) <- repl]) (Vector.concat [normalized e.vector | (_, e) <- repl])
                }

    base = v0 {dimensions = dims, modelIndex, slots = foldr (IntMap.delete . fromIntegral) v0.slots removed}
    appended = foldl' fill base (chunksFor base new)
    chunksFor v es = case Boxed.unsnoc v.segments of
      Just (_, lastSeg) | room > 0 -> let (first, rest) = splitAt room es in [first | not (null first)] <> chunks rest
        where
          room = segmentSize - Vector.length lastSeg.ids
      _ -> chunks es
    chunks [] = []
    chunks es = let (first, rest) = splitAt segmentSize es in first : chunks rest
    fill v es = case Boxed.unsnoc v.segments of
      Just (before, lastSeg)
        | Vector.length lastSeg.ids + length es <= segmentSize ->
            let s = Boxed.length before
                start = Vector.length lastSeg.ids
             in v {segments = Boxed.snoc before (lastSeg <> segment es), slots = insertSlots s start es v.slots}
      _ -> v {segments = Boxed.snoc v.segments (segment es), slots = insertSlots (Boxed.length v.segments) 0 es v.slots}
    segment es =
      Segment
        { ids = Vector.fromList (map (.paperId) es),
          models = Vector.fromList [modelIndex Map.! e.model | e <- es],
          floats = Vector.concat (map (normalized . (.vector)) es)
        }
    insertSlots s start es slots = foldl' (\m (i, e) -> IntMap.insert (fromIntegral e.paperId) (s, i) m) slots (zip [start ..] es)

instance Semigroup Segment where
  a <> b = Segment (a.ids <> b.ids) (a.models <> b.models) (a.floats <> b.floats)

normalized :: Vector Float -> Vector Float
normalized xs =
  let norm = sqrt (Vector.sum (Vector.map (\x -> x * x) xs))
   in if norm > 0 then Vector.map (/ norm) xs else xs

vectorOf :: Int64 -> Vectors -> Maybe (Text, Vector Float)
vectorOf paperId v = do
  (s, i) <- IntMap.lookup (fromIntegral paperId) v.slots
  let seg = v.segments Boxed.! s
      m = seg.models Vector.! i
  name <- lookupKey m v.modelIndex
  pure (name, Vector.slice (i * v.dimensions) v.dimensions seg.floats)
  where
    lookupKey m = fmap fst . safeHead . filter ((== m) . snd) . Map.toList

nearest :: Int -> (Int64 -> Bool) -> Text -> Vector Float -> Vectors -> [(Int64, Double)]
nearest limit wanted model query v = case Map.lookup model v.modelIndex of
  Just m
    | Vector.length query == v.dimensions,
      limit > 0 ->
        let unit = normalized query
            parts = map (\seg -> nearestIn m unit seg Set.empty) (Boxed.toList v.segments)
            best = foldr par () parts `pseq` foldl' (\acc part -> keepBest (Set.union acc part)) Set.empty parts
            keepBest found = Set.drop (Set.size found - limit) found
         in [(paperId, realToFrac similarity) | (similarity, paperId) <- sortOn Down (Set.toList best)]
  _ -> []
  where
    dims = v.dimensions
    nearestIn m unit seg acc0 = go acc0 0
      where
        !ids = seg.ids
        !models = seg.models
        !fs = seg.floats
        n = Vector.length ids
        go !acc i
          | i >= n = acc
          | paperId < 0 || Vector.unsafeIndex models i /= m || not (wanted paperId) = go acc (i + 1)
          | Set.size acc < limit = go (Set.insert (similarity, paperId) acc) (i + 1)
          | similarity > fst (Set.findMin acc) = go (Set.insert (similarity, paperId) (Set.deleteMin acc)) (i + 1)
          | otherwise = go acc (i + 1)
          where
            paperId = Vector.unsafeIndex ids i
            similarity = dot fs unit (i * dims) dims

-- Four sums at once, so that each addition needn't wait for the one before.
dot :: Vector Float -> Vector Float -> Int -> Int -> Float
dot fs unit base dims = loop 0 0 0 0 0
  where
    at d = Vector.unsafeIndex fs (base + d) * Vector.unsafeIndex unit d
    loop :: Float -> Float -> Float -> Float -> Int -> Float
    loop !a !b !c !e d
      | d + 4 <= dims = loop (a + at d) (b + at (d + 1)) (c + at (d + 2)) (e + at (d + 3)) (d + 4)
      | d < dims = loop (a + at d) b c e (d + 1)
      | otherwise = a + b + c + e

safeHead :: [a] -> Maybe a
safeHead = \case [] -> Nothing; x : _ -> Just x
