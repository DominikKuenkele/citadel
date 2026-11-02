{-# LANGUAGE QuasiQuotes #-}

module Citadel.Db.SourceStates (lastCheck, saveCheck) where

import Data.Text (Text)
import Hasql.Session (Session)
import Hasql.Session qualified as Session
import Hasql.TH (maybeStatement, resultlessStatement)

-- The last ETag a source delivered and whether it was checked within the last day.
lastCheck :: Text -> Session (Maybe (Maybe Text, Bool))
lastCheck source =
  Session.statement
    source
    [maybeStatement|
      select etag :: text?, (checked_at > now() - interval '1 day') :: bool
      from source_states where source = $1 :: text
    |]

saveCheck :: Text -> Maybe Text -> Session ()
saveCheck source etag =
  Session.statement
    (source, etag)
    [resultlessStatement|
      insert into source_states (source, etag, checked_at) values ($1 :: text, $2 :: text?, now())
      on conflict (source) do update set etag = excluded.etag, checked_at = excluded.checked_at
    |]
