{-# LANGUAGE QuasiQuotes #-}

module Citadel.Db.Users (signIn) where

import Citadel.Domain.User (UserId (..))
import Data.Text (Text)
import Hasql.Session (Session)
import Hasql.Session qualified as Session
import Hasql.TH (singletonStatement)

-- A new user takes over the rows from before there were users, if nobody has yet.
signIn :: Text -> Text -> Session UserId
signIn subject name =
  UserId
    <$> Session.statement
      (subject, name)
      [singletonStatement|
        with existing as (
          select id from users where subject = $1 :: text
        ),
        claimed as (
          update users set subject = $1 :: text, name = $2 :: text
          where id = (select min(id) from users where subject is null)
            and not exists (select 1 from existing)
          returning id
        ),
        created as (
          insert into users (subject, name)
          select $1 :: text, $2 :: text
          where not exists (select 1 from existing) and not exists (select 1 from claimed)
          returning id
        )
        select id :: int8 from (
          select id from existing union all select id from claimed union all select id from created
        ) as signed_in
      |]
