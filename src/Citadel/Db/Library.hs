{-# LANGUAGE QuasiQuotes #-}

module Citadel.Db.Library (change) where

import Citadel.Domain.Library (Entry (..), holdsAnything, noEntry, parseStatus, statusText)
import Citadel.Domain.User (UserId (..))
import Data.Int (Int64)
import Hasql.Session (Session)
import Hasql.TH (maybeStatement, resultlessStatement)
import Hasql.Transaction qualified as Transaction
import Hasql.Transaction.Sessions qualified as Transaction

-- Applies a change to a paper's entry, creating it or removing it when it ends up empty.
-- Returns the entry as it is now. Serializable, since a paper without an entry has no row to
-- lock, and two changes at once would otherwise both start from no entry.
change :: UserId -> Int64 -> (Entry -> Entry) -> Session Entry
change (UserId userId) paperId f = Transaction.transaction Transaction.Serializable Transaction.Write $ do
  current <-
    Transaction.statement
      (userId, paperId)
      [maybeStatement|
        select status :: text?, starred :: bool, note :: text?
        from library_entries where user_id = $1 :: int8 and paper_id = $2 :: int8
      |]
  let entry = f (maybe noEntry (\(status, starred, note) -> Entry {status = status >>= parseStatus, starred, note}) current)
  if holdsAnything entry
    then
      Transaction.statement
        (userId, paperId, statusText <$> entry.status, entry.starred, entry.note)
        [resultlessStatement|
          insert into library_entries (user_id, paper_id, status, starred, note)
          values ($1 :: int8, $2 :: int8, $3 :: text?, $4 :: bool, $5 :: text?)
          on conflict (user_id, paper_id) do update
          set status = excluded.status, starred = excluded.starred, note = excluded.note
        |]
    else
      Transaction.statement
        (userId, paperId)
        [resultlessStatement| delete from library_entries where user_id = $1 :: int8 and paper_id = $2 :: int8 |]
  pure entry
