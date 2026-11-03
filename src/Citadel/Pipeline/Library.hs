module Citadel.Pipeline.Library (changeEntry) where

import Citadel.App (App)
import Citadel.Db (runDb)
import Citadel.Db.Library qualified as Library
import Citadel.Domain.Library (Entry)
import Citadel.Domain.User (UserId)
import Citadel.Telemetry (traced)
import Data.Int (Int64)

changeEntry :: UserId -> Int64 -> (Entry -> Entry) -> App Entry
changeEntry user paperId f = traced "change_library_entry" (runDb (Library.change user paperId f))
