{-# LANGUAGE QuasiQuotes #-}

module Citadel.Db.AppTokens (AppToken (..), Login (..), insert, insertAssistant, list, remove, ownerOf, seen, lastSeen, saveLogin, takeLogin) where

import Citadel.Domain.User (User (..), UserId (..))
import Data.Foldable (toList)
import Data.Int (Int64)
import Data.Text (Text)
import Data.Time (UTCTime)
import Hasql.Session (Session)
import Hasql.Session qualified as Session
import Hasql.TH (maybeStatement, resultlessStatement, vectorStatement)

data AppToken = AppToken
  { tokenId :: Int64,
    name :: Text,
    createdAt :: UTCTime,
    lastSeenAt :: Maybe UTCTime
  }

data Login = Login
  { user :: UserId,
    device :: Text,
    challenge :: Text
  }

-- Under a device's name, so that signing it in again leaves one entry, not an old one beside it.
insert :: UserId -> Text -> Text -> Session ()
insert (UserId userId) name hash =
  Session.statement
    (userId, name, hash)
    [resultlessStatement|
      with replaced as (delete from app_tokens where user_id = $1 :: int8 and name = $2 :: text and kind = 'device')
      insert into app_tokens (user_id, name, hash) values ($1 :: int8, $2 :: text, $3 :: text)
    |]

-- An assistant's, which no device signing in replaces.
insertAssistant :: UserId -> Text -> Text -> Session ()
insertAssistant (UserId userId) name hash =
  Session.statement
    (userId, name, hash)
    [resultlessStatement| insert into app_tokens (user_id, name, hash, kind) values ($1 :: int8, $2 :: text, $3 :: text, 'assistant') |]

list :: UserId -> Session [AppToken]
list (UserId userId) =
  map (\(tokenId, name, createdAt, lastSeenAt) -> AppToken {tokenId, name, createdAt, lastSeenAt}) . toList
    <$> Session.statement
      userId
      [vectorStatement| select id :: int8, name :: text, created_at :: timestamptz, last_seen_at :: timestamptz? from app_tokens where user_id = $1 :: int8 order by created_at, id |]

remove :: UserId -> Int64 -> Session ()
remove (UserId userId) tokenId =
  Session.statement
    (userId, tokenId)
    [resultlessStatement| delete from app_tokens where user_id = $1 :: int8 and id = $2 :: int8 |]

-- Logins nobody picked up are cleared along the way.
saveLogin :: Text -> UserId -> Text -> Text -> Session ()
saveLogin codeHash (UserId userId) device challenge = do
  Session.statement () [resultlessStatement| delete from app_logins where created_at <= now() - interval '5 minutes' |]
  Session.statement
    (codeHash, userId, device, challenge)
    [resultlessStatement| insert into app_logins (code_hash, user_id, device, challenge) values ($1 :: text, $2 :: int8, $3 :: text, $4 :: text) |]

takeLogin :: Text -> Session (Maybe Login)
takeLogin codeHash =
  fmap (\(userId, device, challenge) -> Login {user = UserId userId, device, challenge})
    <$> Session.statement
      codeHash
      [maybeStatement| delete from app_logins where code_hash = $1 :: text and created_at > now() - interval '5 minutes' returning user_id :: int8, device :: text, challenge :: text |]

ownerOf :: Text -> Session (Maybe User)
ownerOf hash =
  fmap (\(userId, name) -> User {userId = UserId userId, name})
    <$> Session.statement
      hash
      [maybeStatement| select u.id :: int8, u.name :: text from app_tokens t join users u on u.id = t.user_id where t.hash = $1 :: text |]

-- At most every few minutes, as every request of an app comes with its token.
seen :: Text -> Session ()
seen hash =
  Session.statement
    hash
    [resultlessStatement|
      update app_tokens set last_seen_at = now()
      where hash = $1 :: text and (last_seen_at is null or last_seen_at < now() - interval '5 minutes')
    |]

-- Seconds since each device was last seen, by its name.
lastSeen :: Session [(Text, Double)]
lastSeen =
  toList
    <$> Session.statement
      ()
      [vectorStatement|
        select name :: text, extract(epoch from now() - last_seen_at) :: float8
        from app_tokens where last_seen_at is not null
      |]
