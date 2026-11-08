module Citadel.Pipeline.Sync (Pull (..), pull, apply) where

import Citadel.App (App)
import Citadel.Db (runDb)
import Citadel.Db.Library qualified as Library
import Citadel.Db.Papers qualified as Papers
import Citadel.Domain.Library (Group (..), withStar, withStatus)
import Citadel.Domain.Paper (StoredPaper (..))
import Citadel.Domain.Scoring (Scored)
import Citadel.Domain.Sync (Change (..))
import Citadel.Domain.User (UserId)
import Citadel.Pipeline.Library qualified as Pipeline.Library
import Citadel.Pipeline.Papers (libraryPapers)
import Citadel.Pipeline.Pdfs qualified as Pipeline.Pdfs
import Citadel.Telemetry (count, logInfo, traced)
import Control.Monad (foldM)
import Data.Foldable (for_)
import Data.Int (Int64)
import Data.List (find)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as Text

data Pull = Pull
  { revision :: Int64,
    papers :: [(Scored, StoredPaper, Maybe Text)],
    removed :: [Int64]
  }

-- What changed since a device's revision, or the whole library for one that has none yet. The
-- revision is read first: a change arriving meanwhile is then sent again, rather than skipped.
pull :: UserId -> Int64 -> App Pull
pull user since = traced "sync_pull" $ do
  count "citadel.sync.pulls" [("kind", if since <= 0 then "whole" else "changes")]
  revision <- runDb (Library.currentRevision user)
  changed <- if since <= 0 then pure Nothing else Just . Set.fromList <$> runDb (Library.changedSince user since)
  papers <- libraryPapers user changed
  let present = Set.fromList [p.paperId | (_, p) <- papers]
      removed = maybe [] (Set.toList . (`Set.difference` present)) changed
  hashes <- runDb (Library.pdfHashes user (Set.toList present))
  pure Pull {revision, papers = [(s, p, Map.lookup p.paperId hashes) | (s, p) <- papers], removed}

-- Each change in turn, with why it was refused, if it was, and the real ids of the new groups.
apply :: UserId -> [Change] -> App ([Maybe Text], Map Int64 Int64)
apply user changes = traced "sync_push" $ do
  (results, ids) <- foldM step ([], Map.empty) changes
  pure (reverse results, ids)
  where
    step (results, ids) change = do
      (result, ids') <- applyOne user ids change
      count "citadel.sync.changes" [("change", kind change), ("outcome", maybe "applied" (const "refused") result)]
      for_ result $ \reason -> logInfo ("Sync refused " <> kind change <> ": " <> reason)
      pure (result : results, ids')
    kind = \case
      SetStatus {} -> "setStatus"
      SetStar {} -> "setStar"
      JoinGroup {} -> "joinGroup"
      LeaveGroup {} -> "leaveGroup"
      ImportPdf {} -> "importPdf"
      CreateGroup {} -> "createGroup"
      RenameGroup {} -> "renameGroup"
      MoveGroup {} -> "moveGroup"
      DeleteGroup {} -> "deleteGroup"

applyOne :: UserId -> Map Int64 Int64 -> Change -> App (Maybe Text, Map Int64 Int64)
applyOne user ids = \case
  SetStatus {paperId, status} -> onPaper paperId (Nothing <$ Pipeline.Library.changeEntry user paperId (withStatus status))
  SetStar {paperId, starred} -> onPaper paperId (Nothing <$ Pipeline.Library.changeEntry user paperId (withStar starred))
  JoinGroup {paperId, groupId} -> onPaper paperId (member paperId groupId True)
  LeaveGroup {paperId, groupId} -> onPaper paperId (member paperId groupId False)
  ImportPdf {paperId} -> onPaper paperId (either Just (const Nothing) <$> Pipeline.Pdfs.importPdf user paperId)
  CreateGroup {groupId, parent, name} -> do
    let place = real <$> parent
    -- Already there: this is a repeat, or another device had the same idea.
    existing <- named place name
    created <- case existing of
      Just _ -> pure (Right ())
      Nothing -> Pipeline.Library.createGroup user place name
    made <- either (const (pure Nothing)) (const (named place name)) created
    pure (either Just (const Nothing) created, maybe ids (\g -> Map.insert groupId g.groupId ids) made)
  RenameGroup {groupId, name} -> unchanged (refusal <$> Pipeline.Library.renameGroup user (real groupId) name)
  MoveGroup {groupId, parent, position} -> unchanged (refusal <$> Pipeline.Library.moveGroup user (real groupId) (real <$> parent) position)
  DeleteGroup {groupId} -> unchanged (Nothing <$ Pipeline.Library.deleteGroup user (real groupId))
  where
    real group = Map.findWithDefault group group ids
    refusal = either Just (const Nothing)
    unchanged action = (\result -> (result, ids)) <$> action
    onPaper paperId action = do
      known <- runDb (Papers.papersByIds [paperId])
      unchanged (if null known then pure (Just "This paper no longer exists.") else action)
    member paperId group joining =
      maybe (Just "That group no longer exists.") (const Nothing)
        <$> Pipeline.Library.setMembership user paperId (real group) joining
    named place name =
      find (\g -> g.parentId == place && g.name == Text.strip name) <$> runDb (Library.listGroups user)
