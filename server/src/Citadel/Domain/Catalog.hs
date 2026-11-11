{-# LANGUAGE TupleSections #-}

-- Kept in memory so that a list doesn't read the whole table, in unboxed columns, which the
-- garbage collector doesn't walk.
module Citadel.Domain.Catalog
  ( CatalogPaper (..),
    catalogPaper,
    Catalog,
    empty,
    fromList,
    update,
    size,
    toList,
    lookup,
    CollectionScale (..),
    collectionScale,
  )
where

import Data.Int (Int32, Int64)
import Data.List (sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Unsafe qualified as Unsafe
import Data.Time (Day (..))
import Data.Vector qualified as Boxed
import Data.Vector.Unboxed (Vector)
import Data.Vector.Unboxed qualified as Vector
import Prelude hiding (lookup)

data CatalogPaper = CatalogPaper
  { paperId :: !Int64,
    publishedOn :: !Day,
    citationCount :: !(Maybe Int32),
    authorReputation :: !(Maybe Double),
    venueKey :: !(Maybe Text),
    imported :: !Bool,
    titleWords :: !Text,
    authorWords :: !Text
  }
  deriving stock (Eq, Show)

catalogPaper :: Int64 -> Day -> Maybe Int32 -> Maybe Double -> Maybe Text -> Bool -> Text -> [Text] -> CatalogPaper
catalogPaper paperId publishedOn citationCount authorReputation venueKey imported title authors =
  CatalogPaper {paperId, publishedOn, citationCount, authorReputation, venueKey, imported, titleWords = Text.toLower title, authorWords = Text.toLower (Text.unwords authors)}

-- Missing values are negative, as no count, reputation or venue index is.
data Catalog = Catalog
  { ids :: !(Vector Int64),
    days :: !(Vector Int32),
    citations :: !(Vector Int32),
    reputations :: !(Vector Double),
    venues :: !(Vector Int32),
    importeds :: !(Vector Bool),
    venueNames :: !(Boxed.Vector Text),
    venueIndex :: !(Map Text Int32),
    titles :: !Buffer,
    authors :: !Buffer
  }

data Buffer = Buffer !Text !(Vector Int)

empty :: Catalog
empty = fromList []

fromList :: [CatalogPaper] -> Catalog
fromList papers = fromSorted (Map.elems (Map.fromList [(p.paperId, p) | p <- papers]))

fromSorted :: [CatalogPaper] -> Catalog
fromSorted sorted =
  Catalog
    { ids = column (.paperId),
      days = column (dayOf . (.publishedOn)),
      citations = column (fromMaybe (-1) . (.citationCount)),
      reputations = column (fromMaybe (-1) . (.authorReputation)),
      venues = column (maybe (-1) (venueIndex Map.!) . (.venueKey)),
      importeds = column (.imported),
      venueNames = Boxed.fromList names,
      venueIndex,
      titles = buffer (map (.titleWords) sorted),
      authors = buffer (map (.authorWords) sorted)
    }
  where
    column :: (Vector.Unbox a) => (CatalogPaper -> a) -> Vector a
    column f = Vector.fromListN (length sorted) (map f sorted)
    names = Set.toList (Set.fromList [v | Just v <- map (.venueKey) sorted])
    venueIndex = Map.fromList (zip names [0 ..])

buffer :: [Text] -> Buffer
buffer texts = Buffer (Text.concat texts) (Vector.fromList (scanl (+) 0 (map Unsafe.lengthWord8 texts)))

slice :: Buffer -> Int -> Text
slice (Buffer text offsets) i =
  let start = offsets Vector.! i
   in Unsafe.takeWord8 (offsets Vector.! (i + 1) - start) (Unsafe.dropWord8 start text)

-- Changes to stored papers' numbers, by far the most, are written into copies of the
-- columns; only new or removed papers and changed texts rebuild them.
update :: [CatalogPaper] -> [Int64] -> Catalog -> Catalog
update [] [] c = c
update changed removed c
  | null removed,
    Just positions <- traverse (\p -> (,p) <$> indexOf p.paperId c.ids) changed,
    all (\(i, p) -> slice c.titles i == p.titleWords && slice c.authors i == p.authorWords) positions =
      patch positions c
  | otherwise = fromSorted (merge (toList c) (sortOn (.paperId) changed))
  where
    gone = Set.fromList removed
    merge old new = case (old, new) of
      (o : os, n : ns)
        | o.paperId < n.paperId -> keep o (merge os new)
        | o.paperId == n.paperId -> keep n (merge os ns)
        | otherwise -> keep n (merge old ns)
      (os, []) -> foldr keep [] os
      ([], ns) -> foldr keep [] ns
    keep p rest = if Set.member p.paperId gone then rest else p : rest

patch :: [(Int, CatalogPaper)] -> Catalog -> Catalog
patch positions c =
  c
    { days = column c.days (dayOf . (.publishedOn)),
      citations = column c.citations (fromMaybe (-1) . (.citationCount)),
      reputations = column c.reputations (fromMaybe (-1) . (.authorReputation)),
      venues = column c.venues (maybe (-1) (venueIndex Map.!) . (.venueKey)),
      importeds = column c.importeds (.imported),
      venueNames = c.venueNames <> Boxed.fromList added,
      venueIndex
    }
  where
    column :: (Vector.Unbox a) => Vector a -> (CatalogPaper -> a) -> Vector a
    column old f = Vector.update old (Vector.fromList [(i, f p) | (i, p) <- positions])
    added = Set.toList (Set.fromList [v | (_, p) <- positions, Just v <- [p.venueKey], not (Map.member v c.venueIndex)])
    venueIndex = Map.union c.venueIndex (Map.fromList (zip added [fromIntegral (Boxed.length c.venueNames) ..]))

size :: Catalog -> Int
size c = Vector.length c.ids

toList :: Catalog -> [CatalogPaper]
toList c = map (at c) [0 .. size c - 1]

lookup :: Int64 -> Catalog -> Maybe CatalogPaper
lookup paperId c = at c <$> indexOf paperId c.ids

at :: Catalog -> Int -> CatalogPaper
at c i =
  CatalogPaper
    { paperId = c.ids Vector.! i,
      publishedOn = ModifiedJulianDay (fromIntegral (c.days Vector.! i)),
      citationCount = present (c.citations Vector.! i),
      authorReputation = present (c.reputations Vector.! i),
      venueKey = (c.venueNames Boxed.!) . fromIntegral <$> present (c.venues Vector.! i),
      imported = c.importeds Vector.! i,
      titleWords = slice c.titles i,
      authorWords = slice c.authors i
    }
  where
    present :: (Ord a, Num a) => a -> Maybe a
    present x = if x < 0 then Nothing else Just x

data CollectionScale = CollectionScale {highestRate :: Double, bestReputation :: Double}
  deriving stock (Eq, Show)

collectionScale :: (Day -> Day -> Double -> Double) -> Day -> Catalog -> CollectionScale
collectionScale rate today c =
  Vector.ifoldl' step (CollectionScale 0 0) c.ids
  where
    step acc i _
      | c.importeds Vector.! i = acc
      | otherwise =
          let cited = c.citations Vector.! i
              day = ModifiedJulianDay (fromIntegral (c.days Vector.! i))
           in CollectionScale
                { highestRate = if cited < 0 then acc.highestRate else max acc.highestRate (rate today day (fromIntegral cited)),
                  bestReputation = max acc.bestReputation (c.reputations Vector.! i)
                }

dayOf :: Day -> Int32
dayOf = fromIntegral . toModifiedJulianDay

indexOf :: Int64 -> Vector Int64 -> Maybe Int
indexOf paperId sortedIds = go 0 (Vector.length sortedIds)
  where
    go lo hi
      | lo >= hi = Nothing
      | otherwise =
          let mid = (lo + hi) `div` 2
           in case compare (sortedIds Vector.! mid) paperId of
                LT -> go (mid + 1) hi
                GT -> go lo mid
                EQ -> Just mid
