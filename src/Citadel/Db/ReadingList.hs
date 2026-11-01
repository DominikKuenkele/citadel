{-# LANGUAGE QuasiQuotes #-}

module Citadel.Db.ReadingList (add, remove) where

import Data.Int (Int64)
import Hasql.Session (Session)
import Hasql.Session qualified as Session
import Hasql.TH (resultlessStatement)

add :: Int64 -> Session ()
add paperId = do
  Session.statement
    paperId
    [resultlessStatement| insert into reading_list (paper_id) values ($1 :: int8) on conflict do nothing |]
  Session.statement
    paperId
    [resultlessStatement| insert into paper_actions (paper_id, action) values ($1 :: int8, 'read_later') |]

remove :: Int64 -> Session ()
remove paperId =
  Session.statement
    paperId
    [resultlessStatement| delete from reading_list where paper_id = $1 :: int8 |]
