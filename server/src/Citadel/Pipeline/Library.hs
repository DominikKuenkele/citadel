module Citadel.Pipeline.Library (changeEntry, addPaper, setMembership, createGroup, renameGroup, moveGroup, deleteGroup) where

import Citadel.App (App)
import Citadel.Db (runDb)
import Citadel.Db.Library qualified as Library
import Citadel.Domain.Library (Entry, Group (..), ReadStatus, canMoveUnder, inGroup, parseGroupName, placeAt, withStatus, withSubgroups)
import Citadel.Domain.Paper (PaperRef)
import Citadel.Domain.User (UserId)
import Citadel.Pipeline.Ingest (findOrImport)
import Citadel.Telemetry (traced)
import Control.Monad (when)
import Data.Foldable (for_)
import Data.Int (Int64)
import Data.Text (Text)

changeEntry :: UserId -> Int64 -> (Entry -> Entry) -> App Entry
changeEntry user paperId f = traced "change_library_entry" (runDb (Library.change user paperId f))

-- By its arXiv or Anthology id, importing it from arXiv if Citadel doesn't have it yet, with a
-- status and in a group of the user's. The paper's id and its entry, or why it can't be added.
addPaper :: UserId -> PaperRef -> ReadStatus -> Maybe Int64 -> App (Either Text (Int64, Entry))
addPaper user ref status group = traced "add_paper" $ do
  groups <- runDb (Library.listGroups user)
  if maybe False (\g -> all ((/= g) . (.groupId)) groups) group
    then pure (Left "There is no such group.")
    else
      findOrImport ref >>= \case
        Nothing -> pure (Left "Neither Citadel nor arXiv has this paper.")
        Just paperId -> Right . (paperId,) <$> runDb (Library.change user paperId (withStatus (Just status) . maybe id (`inGroup` True) group))

-- Nothing when the group isn't the user's.
setMembership :: UserId -> Int64 -> Int64 -> Bool -> App (Maybe Entry)
setMembership user paperId group member = traced "set_group_membership" $ do
  groups <- runDb (Library.listGroups user)
  if any ((== group) . (.groupId)) groups
    then Just <$> runDb (Library.change user paperId (inGroup group member))
    else pure Nothing

createGroup :: UserId -> Maybe Int64 -> Text -> App (Either Text ())
createGroup user parent typed = traced "create_group" $ do
  groups <- runDb (Library.listGroups user)
  case checked groups Nothing parent typed of
    Left problem -> pure (Left problem)
    Right name -> maybe (Left (taken name)) (const (Right ())) <$> runDb (Library.createGroup user parent name)

renameGroup :: UserId -> Int64 -> Text -> App (Either Text ())
renameGroup user group typed = traced "rename_group" $ do
  groups <- runDb (Library.listGroups user)
  case [g | g <- groups, g.groupId == group] of
    [] -> pure (Left "There is no such group.")
    g : _ -> case checked groups (Just group) g.parentId typed of
      Left problem -> pure (Left problem)
      Right name -> Right <$> runDb (Library.renameGroup user group name)

-- Dropping a group among others under a parent, at an index among them.
moveGroup :: UserId -> Int64 -> Maybe Int64 -> Int -> App (Either Text ())
moveGroup user group parent index = traced "move_group" $ do
  groups <- runDb (Library.listGroups user)
  case [g | g <- groups, g.groupId == group] of
    [] -> pure (Left "There is no such group.")
    g : _ -> case checked groups (Just group) parent g.name of
      Left problem -> pure (Left problem)
      Right _
        | not (canMoveUnder groups group parent) -> pure (Left "A group can't move below itself.")
        | otherwise -> Right <$> runDb (Library.moveGroup user group parent (placeAt groups group parent index))

-- Papers that were only in the library through the deleted groups leave it.
deleteGroup :: UserId -> Int64 -> App ()
deleteGroup user group = traced "delete_group" $ do
  groups <- runDb (Library.listGroups user)
  papers <- runDb (Library.papersInGroups user (withSubgroups groups group))
  deleted <- runDb (Library.deleteGroup user group)
  when deleted $ for_ papers (\paper -> runDb (Library.change user paper id))

-- The name a group gets under the parent, if the parent is the user's and no other group
-- there has it.
checked :: [Group] -> Maybe Int64 -> Maybe Int64 -> Text -> Either Text Text
checked groups self parent typed
  | Just p <- parent, p `notElem` map (.groupId) groups = Left "There is no such parent group."
  | otherwise = case parseGroupName typed of
      Nothing -> Left "A group needs a name."
      Just name
        | any (\g -> g.parentId == parent && g.name == name && Just g.groupId /= self) groups -> Left (taken name)
        | otherwise -> Right name

taken :: Text -> Text
taken name = "There already is a group " <> name <> " there."
