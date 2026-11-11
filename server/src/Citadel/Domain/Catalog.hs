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
    VenueSummary (..),
    venueSummaries,
    s2VenueCounts,
    indexOf,
  )
where

import Data.Int (Int32, Int64)
import Data.IntMap.Strict qualified as IntMap
import Data.List (sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust)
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
    inAnthology :: !Bool,
    proceedings :: !(Maybe Text),
    s2Venue :: !(Maybe Text),
    titleWords :: !Text,
    authorWords :: !Text
  }
  deriving stock (Eq, Show)

-- With the title and authors lowercased, as word search matches them.
catalogPaper :: CatalogPaper -> CatalogPaper
catalogPaper p = p {titleWords = Text.toLower p.titleWords, authorWords = Text.toLower p.authorWords}

-- Missing values are negative, as no count, reputation or venue index is.
data Catalog = Catalog
  { ids :: !(Vector Int64),
    days :: !(Vector Int32),
    citations :: !(Vector Int32),
    reputations :: !(Vector Double),
    venues :: !(Vector Int32),
    importeds :: !(Vector Bool),
    anthologies :: !(Vector Bool),
    proceedingses :: !(Vector Int32),
    s2Venues :: !(Vector Int32),
    names :: !Names,
    titles :: !Buffer,
    authors :: !Buffer
  }

data Buffer = Buffer !Text !(Vector Int)

-- Venues and proceedings titles repeat across many papers, so each is stored once.
data Names = Names !(Boxed.Vector Text) !(Map Text Int32)

named :: Names -> Maybe Text -> Int32
named (Names _ index) = maybe (-1) (index Map.!)

nameAt :: Names -> Int32 -> Maybe Text
nameAt (Names list _) i = if i < 0 then Nothing else Just (list Boxed.! fromIntegral i)

withNames :: [CatalogPaper] -> Names -> Names
withNames papers known@(Names list index) =
  let added = Set.toList (Set.fromList [n | p <- papers, Just n <- [p.venueKey, p.proceedings, p.s2Venue], not (Map.member n index)])
   in if null added then known else Names (list <> Boxed.fromList added) (Map.union index (Map.fromList (zip added [fromIntegral (Boxed.length list) ..])))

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
      venues = column (named names . (.venueKey)),
      importeds = column (.imported),
      anthologies = column (.inAnthology),
      proceedingses = column (named names . (.proceedings)),
      s2Venues = column (named names . (.s2Venue)),
      names,
      titles = buffer (map (.titleWords) sorted),
      authors = buffer (map (.authorWords) sorted)
    }
  where
    column :: (Vector.Unbox a) => (CatalogPaper -> a) -> Vector a
    column f = Vector.fromListN (length sorted) (map f sorted)
    names = withNames sorted (Names Boxed.empty Map.empty)

buffer :: [Text] -> Buffer
buffer texts = Buffer (Text.concat texts) (Vector.fromList (scanl (+) 0 (map Unsafe.lengthWord8 texts)))

slice :: Buffer -> Int -> Text
slice (Buffer text offsets) i =
  let start = offsets Vector.! i
   in Unsafe.takeWord8 (offsets Vector.! (i + 1) - start) (Unsafe.dropWord8 start text)

-- Changes to stored papers' numbers, by far the most, are written into copies of the
-- columns; only new or removed papers and changed texts rebuild them. A sync can read a
-- change again, so removals already applied are ignored.
update :: [CatalogPaper] -> [Int64] -> Catalog -> Catalog
update changed removed c
  | null changed, null stillThere = c
  | null stillThere,
    Just positions <- traverse (\p -> (,p) <$> indexOf p.paperId c.ids) changed,
    all (\(i, p) -> slice c.titles i == p.titleWords && slice c.authors i == p.authorWords) positions =
      patch positions c
  | otherwise = fromSorted (merge (toList c) (sortOn (.paperId) changed))
  where
    stillThere = filter (isJust . (`indexOf` c.ids)) removed
    gone = Set.fromList stillThere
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
      venues = column c.venues (named names . (.venueKey)),
      importeds = column c.importeds (.imported),
      anthologies = column c.anthologies (.inAnthology),
      proceedingses = column c.proceedingses (named names . (.proceedings)),
      s2Venues = column c.s2Venues (named names . (.s2Venue)),
      names
    }
  where
    column :: (Vector.Unbox a) => Vector a -> (CatalogPaper -> a) -> Vector a
    column old f = Vector.update old (Vector.fromList [(i, f p) | (i, p) <- positions])
    names = withNames (map snd positions) c.names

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
      venueKey = nameAt c.names (c.venues Vector.! i),
      imported = c.importeds Vector.! i,
      inAnthology = c.anthologies Vector.! i,
      proceedings = nameAt c.names (c.proceedingses Vector.! i),
      s2Venue = nameAt c.names (c.s2Venues Vector.! i),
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

-- Per venue key: its papers, whether any is in the Anthology, and one proceedings title.
data VenueSummary = VenueSummary {papers :: Int64, inAnthology :: Bool, example :: Maybe Text}
  deriving stock (Eq, Show)

venueSummaries :: Catalog -> Map Text VenueSummary
venueSummaries c =
  Map.fromList [(name, summary) | (v, summary) <- IntMap.toList counted, Just name <- [nameAt c.names (fromIntegral v)]]
  where
    counted = Vector.ifoldl' step IntMap.empty c.venues
    step acc i v
      | v < 0 = acc
      | otherwise = IntMap.insertWith combine (fromIntegral v) (VenueSummary 1 (c.anthologies Vector.! i) (nameAt c.names (c.proceedingses Vector.! i))) acc
    combine new old = VenueSummary (old.papers + 1) (old.inAnthology || new.inAnthology) (minJust old.example new.example)
    minJust a b = maybe b (\x -> Just (maybe x (min x) b)) a

-- Per Semantic Scholar venue: its papers, and how many of them are in the Anthology.
s2VenueCounts :: Catalog -> Map Text (Int64, Int64)
s2VenueCounts c =
  Map.fromList [(name, counts) | (v, counts) <- IntMap.toList counted, Just name <- [nameAt c.names (fromIntegral v)]]
  where
    counted = Vector.ifoldl' step IntMap.empty c.s2Venues
    step acc i v
      | v < 0 = acc
      | otherwise = IntMap.insertWith (\(a, b) (x, y) -> (a + x, b + y)) (fromIntegral v) (1, if c.anthologies Vector.! i then 1 else 0) acc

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
