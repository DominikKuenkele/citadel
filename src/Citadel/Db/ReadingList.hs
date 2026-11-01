{-# LANGUAGE QuasiQuotes #-}

module Citadel.Db.ReadingList (add, remove) where

import Citadel.Domain.User (UserId (..))
import Data.Int (Int64)
import Hasql.Session (Session)
import Hasql.Session qualified as Session
import Hasql.TH (resultlessStatement)

add :: UserId -> Int64 -> Session ()
add (UserId userId) paperId = do
  Session.statement
    (userId, paperId)
    [resultlessStatement| insert into reading_list (user_id, paper_id) values ($1 :: int8, $2 :: int8) on conflict do nothing |]
  Session.statement
    (userId, paperId)
    [resultlessStatement| insert into paper_actions (user_id, paper_id, action) values ($1 :: int8, $2 :: int8, 'read_later') |]

remove :: UserId -> Int64 -> Session ()
remove (UserId userId) paperId =
  Session.statement
    (userId, paperId)
    [resultlessStatement| delete from reading_list where user_id = $1 :: int8 and paper_id = $2 :: int8 |]
