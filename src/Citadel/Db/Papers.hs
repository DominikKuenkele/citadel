{-# LANGUAGE QuasiQuotes #-}

module Citadel.Db.Papers (countPapers) where

import Data.Int (Int64)
import Hasql.Session (Session)
import Hasql.Session qualified as Session
import Hasql.TH (singletonStatement)

countPapers :: Session Int64
countPapers =
  Session.statement () [singletonStatement| select count(*) :: int8 from papers |]
