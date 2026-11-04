{-# LANGUAGE QuasiQuotes #-}

module Citadel.Db.Files (StoredFile (..), currentPdf, savePdf, removePdf, referencedHashes) where

import Citadel.Domain.User (UserId (..))
import Data.Foldable (toList)
import Data.Int (Int64)
import Data.Text (Text)
import Hasql.Session (Session)
import Hasql.Session qualified as Session
import Hasql.TH (maybeStatement, resultlessStatement, rowsAffectedStatement, vectorStatement)

data StoredFile = StoredFile
  { sha256 :: Text,
    size :: Int64,
    source :: Text
  }

currentPdf :: UserId -> Int64 -> Session (Maybe StoredFile)
currentPdf (UserId userId) paperId =
  fmap (\(sha256, size, source) -> StoredFile {sha256, size, source})
    <$> Session.statement
      (userId, paperId)
      [maybeStatement|
        select sha256 :: text, size :: int8, source :: text
        from paper_files where user_id = $1 :: int8 and paper_id = $2 :: int8 and kind = 'pdf' and not deleted
      |]

-- Replaces whatever PDF the paper had, under a new revision.
savePdf :: UserId -> Int64 -> StoredFile -> Maybe Text -> Session ()
savePdf (UserId userId) paperId file detail =
  Session.statement
    (userId, paperId, file.sha256, file.size, file.source, detail)
    [resultlessStatement|
      insert into paper_files (user_id, paper_id, kind, sha256, size, source, detail)
      values ($1 :: int8, $2 :: int8, 'pdf', $3 :: text, $4 :: int8, $5 :: text, $6 :: text?)
      on conflict (user_id, paper_id, kind) do update
      set sha256 = excluded.sha256, size = excluded.size, source = excluded.source, detail = excluded.detail,
          added_at = now(), revision = nextval('paper_file_revisions'), deleted = false
    |]

-- Kept as a deleted row, so devices learn it is gone. Whether there was one.
removePdf :: UserId -> Int64 -> Session Bool
removePdf (UserId userId) paperId =
  (> 0)
    <$> Session.statement
      (userId, paperId)
      [rowsAffectedStatement|
        update paper_files set deleted = true, revision = nextval('paper_file_revisions')
        where user_id = $1 :: int8 and paper_id = $2 :: int8 and kind = 'pdf' and not deleted
      |]

-- The files some paper still has; a replaced or removed one is no longer needed.
referencedHashes :: Session [Text]
referencedHashes = toList <$> Session.statement () [vectorStatement| select distinct sha256 :: text from paper_files where not deleted |]
