module Citadel.Domain.Sync (Change (..)) where

import Citadel.Domain.Library (ReadStatus)
import Data.Int (Int64)
import Data.Text (Text)
import GHC.Generics (Generic)

-- What a device did offline, in the order it did it. A group it created goes by a temporary,
-- negative id until the server has given it a real one. All of these can be repeated harmlessly,
-- as a device resends them if it never saw the answer.
data Change
  = SetStatus {paperId :: Int64, status :: Maybe ReadStatus}
  | SetStar {paperId :: Int64, starred :: Bool}
  | JoinGroup {paperId :: Int64, groupId :: Int64}
  | LeaveGroup {paperId :: Int64, groupId :: Int64}
  | CreateGroup {groupId :: Int64, parent :: Maybe Int64, name :: Text}
  | RenameGroup {groupId :: Int64, name :: Text}
  | MoveGroup {groupId :: Int64, parent :: Maybe Int64, position :: Int}
  | DeleteGroup {groupId :: Int64}
  | ImportPdf {paperId :: Int64}
  deriving stock (Eq, Show, Generic)
