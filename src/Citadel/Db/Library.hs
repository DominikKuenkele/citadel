{-# LANGUAGE QuasiQuotes #-}

module Citadel.Db.Library (change, assignKeys, lookUpKeys, adoptKey, listGroups, groupMembers, currentRevision, changedSince, pdfHashes, createGroup, renameGroup, moveGroup, deleteGroup, papersInGroups) where

import Citadel.Domain.Library (Entry (..), Group (..), holdsAnything, noEntry, parseStatus, statusText)
import Citadel.Domain.User (UserId (..))
import Data.Foldable (toList)
import Data.Int (Int64)
import Data.Map.Strict qualified as Map
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Vector qualified as Vector
import Hasql.Session (Session)
import Hasql.Session qualified as Session
import Hasql.TH (maybeStatement, resultlessStatement, rowsAffectedStatement, singletonStatement, vectorStatement)
import Hasql.Transaction qualified as Transaction
import Hasql.Transaction.Sessions qualified as Transaction

-- Applies a change to a paper's entry, creating it or removing it when it ends up empty.
-- Returns the entry as it is now. Serializable, since a paper without an entry has no row to
-- lock, and two changes at once would otherwise both start from no entry. Groups must be the
-- user's; the caller checks that.
change :: UserId -> Int64 -> (Entry -> Entry) -> Session Entry
change (UserId userId) paperId f = Transaction.transaction Transaction.Serializable Transaction.Write $ do
  current <-
    Transaction.statement
      (userId, paperId)
      [maybeStatement|
        select status :: text?, starred :: bool,
               coalesce((select array_agg(group_id) from entry_groups where user_id = $1 :: int8 and paper_id = $2 :: int8), '{}') :: int8[]
        from library_entries where user_id = $1 :: int8 and paper_id = $2 :: int8
      |]
  hasPdf <-
    Transaction.statement
      (userId, paperId)
      [singletonStatement| select exists (select from paper_files where user_id = $1 :: int8 and paper_id = $2 :: int8 and kind = 'pdf' and not deleted) :: bool |]
  let entry = f (maybe noEntry {hasPdf} (\(status, starred, groups) -> Entry {status = status >>= parseStatus, starred, groups = Set.fromList (Vector.toList groups), hasPdf}) current)
  if holdsAnything entry
    then do
      Transaction.statement
        (userId, paperId, statusText <$> entry.status, entry.starred)
        [resultlessStatement|
          insert into library_entries (user_id, paper_id, status, starred)
          values ($1 :: int8, $2 :: int8, $3 :: text?, $4 :: bool)
          on conflict (user_id, paper_id) do update
          set status = excluded.status, starred = excluded.starred
        |]
      let groups = Vector.fromList (Set.toList entry.groups)
      Transaction.statement
        (userId, paperId, groups)
        [resultlessStatement|
          delete from entry_groups
          where user_id = $1 :: int8 and paper_id = $2 :: int8 and group_id <> all ($3 :: int8[])
        |]
      Transaction.statement
        (userId, paperId, groups)
        [resultlessStatement|
          insert into entry_groups (user_id, paper_id, group_id)
          select $1 :: int8, $2 :: int8, id from library_groups where user_id = $1 :: int8 and id = any ($3 :: int8[])
          on conflict do nothing
        |]
    else
      Transaction.statement
        (userId, paperId)
        [resultlessStatement| delete from library_entries where user_id = $1 :: int8 and paper_id = $2 :: int8 |]
  pure entry

currentRevision :: UserId -> Session Int64
currentRevision (UserId userId) =
  Session.statement
    userId
    [singletonStatement| select coalesce(max(revision), 0) :: int8 from library_changes where user_id = $1 :: int8 |]

changedSince :: UserId -> Int64 -> Session [Int64]
changedSince (UserId userId) revision =
  toList
    <$> Session.statement
      (userId, revision)
      [vectorStatement| select paper_id :: int8 from library_changes where user_id = $1 :: int8 and revision > $2 :: int8 |]

-- The content of the papers' stored PDFs, for telling whether a device has it.
pdfHashes :: UserId -> [Int64] -> Session (Map.Map Int64 Text)
pdfHashes (UserId userId) papers =
  Map.fromList . toList
    <$> Session.statement
      (userId, Vector.fromList papers)
      [vectorStatement| select paper_id :: int8, sha256 :: text from paper_files where user_id = $1 :: int8 and paper_id = any ($2 :: int8[]) and kind = 'pdf' and not deleted |]

-- Pairs of group and paper.
groupMembers :: UserId -> Session [(Int64, Int64)]
groupMembers (UserId userId) =
  toList
    <$> Session.statement
      userId
      [vectorStatement| select group_id :: int8, paper_id :: int8 from entry_groups where user_id = $1 :: int8 |]

listGroups :: UserId -> Session [Group]
listGroups (UserId userId) = do
  rows <- Session.statement userId [vectorStatement| select id :: int8, parent_id :: int8?, name :: text, position :: int4 from library_groups where user_id = $1 :: int8 |]
  pure [Group {groupId, parentId, name, position = fromIntegral position} | (groupId, parentId, name, position) <- toList rows]

-- Nothing when a sibling already has the name. A new group comes after its siblings.
createGroup :: UserId -> Maybe Int64 -> Text -> Session (Maybe Int64)
createGroup (UserId userId) parent name =
  Session.statement
    (userId, parent, name)
    [maybeStatement|
      insert into library_groups (user_id, parent_id, name, position)
      select $1 :: int8, $2 :: int8?, $3 :: text, coalesce(max(position) + 1, 0)
      from library_groups where user_id = $1 :: int8 and parent_id is not distinct from $2 :: int8?
      on conflict do nothing returning id :: int8
    |]

renameGroup :: UserId -> Int64 -> Text -> Session ()
renameGroup (UserId userId) groupId name =
  Session.statement
    (userId, groupId, name)
    [resultlessStatement| update library_groups set name = $3 :: text where user_id = $1 :: int8 and id = $2 :: int8 |]

-- Puts the group under the parent, with the given positions for the parent's groups.
moveGroup :: UserId -> Int64 -> Maybe Int64 -> [(Int64, Int)] -> Session ()
moveGroup (UserId userId) groupId parent positions = Transaction.transaction Transaction.ReadCommitted Transaction.Write $ do
  Transaction.statement
    (userId, groupId, parent)
    [resultlessStatement| update library_groups set parent_id = $3 :: int8? where user_id = $1 :: int8 and id = $2 :: int8 |]
  Transaction.statement
    (userId, Vector.fromList (map fst positions), Vector.fromList (map (fromIntegral . snd) positions))
    [resultlessStatement|
      update library_groups set position = placed.position
      from unnest($2 :: int8[], $3 :: int4[]) as placed (id, position)
      where library_groups.user_id = $1 :: int8 and library_groups.id = placed.id
    |]

-- Deletes the groups below it too.
deleteGroup :: UserId -> Int64 -> Session Bool
deleteGroup (UserId userId) groupId =
  (> 0) <$> Session.statement (userId, groupId) [rowsAffectedStatement| delete from library_groups where user_id = $1 :: int8 and id = $2 :: int8 |]

papersInGroups :: UserId -> Set Int64 -> Session [Int64]
papersInGroups (UserId userId) groups =
  toList
    <$> Session.statement
      (userId, Vector.fromList (Set.toList groups))
      [vectorStatement| select distinct paper_id :: int8 from entry_groups where user_id = $1 :: int8 and group_id = any ($2 :: int8[]) |]

-- Of the given papers, those in the user's library with their citation keys, in the given
-- order. Papers without a key get the ones `choose` picks, given the keys the user already
-- has, and keep them. One serializable transaction, so two requests at once can't hand out
-- keys that aren't the stored ones.
assignKeys :: UserId -> [Int64] -> (Set Text -> [Int64] -> [(Int64, Text)]) -> Session (Set Text, [(Int64, Maybe Text)])
assignKeys (UserId userId) papers choose = Transaction.transaction Transaction.Serializable Transaction.Write $ do
  inLibrary <-
    Set.fromList . toList
      <$> Transaction.statement
        (userId, Vector.fromList papers)
        [vectorStatement| select paper_id :: int8 from library_entries where user_id = $1 :: int8 and paper_id = any ($2 :: int8[]) |]
  existing <-
    Map.fromList . toList
      <$> Transaction.statement userId [vectorStatement| select paper_id :: int8, key :: text from citation_keys where user_id = $1 :: int8 |]
  let wanted = filter (`Set.member` inLibrary) papers
      given = choose (Set.fromList (Map.elems existing)) [p | p <- wanted, p `Map.notMember` existing]
      keys = Map.union existing (Map.fromList given)
  Transaction.statement
    (userId, Vector.fromList (map fst given), Vector.fromList (map snd given))
    [resultlessStatement| insert into citation_keys (user_id, paper_id, key) select $1 :: int8, paper, key from unnest($2 :: int8[], $3 :: text[]) as given (paper, key) |]
  pure (Set.fromList (Map.elems keys), [(p, Map.lookup p keys) | p <- wanted])

-- Like assignKeys, without giving out keys.
lookUpKeys :: UserId -> [Int64] -> Session (Set Text, [(Int64, Maybe Text)])
lookUpKeys (UserId userId) papers = do
  inLibrary <-
    Set.fromList . toList
      <$> Session.statement
        (userId, Vector.fromList papers)
        [vectorStatement| select paper_id :: int8 from library_entries where user_id = $1 :: int8 and paper_id = any ($2 :: int8[]) |]
  existing <- Map.fromList . toList <$> Session.statement userId [vectorStatement| select paper_id :: int8, key :: text from citation_keys where user_id = $1 :: int8 |]
  pure (Set.fromList (Map.elems existing), [(p, Map.lookup p existing) | p <- papers, p `Set.member` inLibrary])

-- A key the user brought, for a paper that has none yet, if no other paper has it. In a
-- transaction because the key's uniqueness is checked at commit: in autocommit a clash arrives
-- after the insert's own result, which hasql leaves unread on the connection.
adoptKey :: UserId -> Int64 -> Text -> Session ()
adoptKey (UserId userId) paperId key =
  Transaction.transaction Transaction.Serializable Transaction.Write $
    Transaction.statement
      (userId, paperId, key)
      [resultlessStatement| insert into citation_keys (user_id, paper_id, key) select $1 :: int8, $2 :: int8, $3 :: text where not exists (select 1 from citation_keys where user_id = $1 :: int8 and key = $3 :: text) on conflict (user_id, paper_id) do nothing |]
