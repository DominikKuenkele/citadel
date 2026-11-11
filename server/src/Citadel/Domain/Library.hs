module Citadel.Domain.Library
  ( Entry (..),
    ReadStatus (..),
    Shelf (..),
    onShelf,
    noEntry,
    holdsAnything,
    statusText,
    parseStatus,
    withStatus,
    withStar,
    inGroup,
    Group (..),
    withSubgroups,
    groupCounts,
    canMoveUnder,
    placeAt,
    groupTree,
    groupPath,
    parseGroupName,
  )
where

import Data.Int (Int64)
import Data.List (sortOn)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as Text
import GHC.Generics (Generic)

data Entry = Entry
  { status :: Maybe ReadStatus,
    starred :: Bool,
    groups :: Set Int64,
    -- Stored apart from the entry, but keeps the paper in the library like the marks do.
    hasPdf :: Bool
  }
  deriving stock (Eq, Show)

data ReadStatus = ToRead | HaveRead
  deriving stock (Eq, Show, Enum, Bounded, Generic)

noEntry :: Entry
noEntry = Entry {status = Nothing, starred = False, groups = Set.empty, hasPdf = False}

holdsAnything :: Entry -> Bool
holdsAnything entry = entry /= noEntry

data Shelf = Shelf {wanted :: Maybe ReadStatus, starredOnly :: Bool}
  deriving stock (Eq, Show)

onShelf :: Shelf -> Maybe Entry -> Bool
onShelf shelf = \case
  Nothing -> False
  Just entry -> maybe True ((== entry.status) . Just) shelf.wanted && (not shelf.starredOnly || entry.starred)

statusText :: ReadStatus -> Text
statusText = \case
  ToRead -> "to-read"
  HaveRead -> "read"

parseStatus :: Text -> Maybe ReadStatus
parseStatus text = lookup text [(statusText s, s) | s <- [minBound .. maxBound]]

withStatus :: Maybe ReadStatus -> Entry -> Entry
withStatus status entry = entry {status}

withStar :: Bool -> Entry -> Entry
withStar starred entry = entry {starred}

inGroup :: Int64 -> Bool -> Entry -> Entry
inGroup group member entry = entry {groups = (if member then Set.insert else Set.delete) group entry.groups}

data Group = Group
  { groupId :: Int64,
    parentId :: Maybe Int64,
    name :: Text,
    position :: Int
  }
  deriving stock (Eq, Show)

withSubgroups :: [Group] -> Int64 -> Set Int64
withSubgroups groups root = go (Set.singleton root) [root]
  where
    go seen = \case
      [] -> seen
      parent : rest ->
        let new = [g.groupId | g <- groups, g.parentId == Just parent, g.groupId `Set.notMember` seen]
         in go (foldr Set.insert seen new) (new <> rest)

groupCounts :: [Group] -> [(Int64, Int64)] -> Map Int64 Int
groupCounts groups members =
  Map.fromList [(g.groupId, Set.size (Set.unions [Map.findWithDefault Set.empty sub papers | sub <- Set.toList (withSubgroups groups g.groupId)])) | g <- groups]
  where
    papers = Map.fromListWith Set.union [(group, Set.singleton paper) | (group, paper) <- members]

canMoveUnder :: [Group] -> Int64 -> Maybe Int64 -> Bool
canMoveUnder groups group = maybe True (`Set.notMember` withSubgroups groups group)

placeAt :: [Group] -> Int64 -> Maybe Int64 -> Int -> [(Int64, Int)]
placeAt groups group parent index = zip (before <> [group] <> after) [0 ..]
  where
    siblings = [g.groupId | g <- sortOn order groups, g.parentId == parent, g.groupId /= group]
    (before, after) = splitAt (max 0 index) siblings

order :: Group -> (Int, Text)
order g = (g.position, Text.toCaseFold g.name)

groupTree :: [Group] -> [(Int, Group)]
groupTree groups = below Nothing 0
  where
    below parent depth =
      concat [(depth, g) : below (Just g.groupId) (depth + 1) | g <- sortOn order groups, g.parentId == parent]

groupPath :: [Group] -> Int64 -> [Text]
groupPath groups = go Set.empty
  where
    go seen groupId = case [g | g <- groups, g.groupId == groupId, groupId `Set.notMember` seen] of
      g : _ -> maybe [] (go (Set.insert groupId seen)) g.parentId <> [g.name]
      [] -> []

parseGroupName :: Text -> Maybe Text
parseGroupName name = let stripped = Text.strip name in if Text.null stripped then Nothing else Just stripped
