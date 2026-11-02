{-# LANGUAGE QuasiQuotes #-}

module Citadel.Db.Users (signIn) where

import Citadel.Domain.User (User (..), UserId (..))
import Data.Text (Text)
import Hasql.Session (Session)
import Hasql.Session qualified as Session
import Hasql.TH (singletonStatement)

-- A new user takes over the rows from before there were users, if nobody has yet. The
-- name is refreshed on every sign-in, since it can change at the auth proxy.
signIn :: Text -> Text -> Session User
signIn subject name =
  (\(userId, signedInAs) -> User {userId = UserId userId, name = signedInAs})
    <$> Session.statement
      (subject, name)
      [singletonStatement|
        with existing as (
          update users set name = $2 :: text where subject = $1 :: text
          returning id, name
        ),
        claimed as (
          update users set subject = $1 :: text, name = $2 :: text
          where id = (select min(id) from users where subject is null)
            and not exists (select 1 from existing)
          returning id, name
        ),
        created as (
          insert into users (subject, name)
          select $1 :: text, $2 :: text
          where not exists (select 1 from existing) and not exists (select 1 from claimed)
          returning id, name
        )
        select id :: int8, name :: text from (
          select id, name from existing union all select id, name from claimed union all select id, name from created
        ) as signed_in
      |]
