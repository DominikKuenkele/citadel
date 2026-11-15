{-# LANGUAGE QuasiQuotes #-}

module Citadel.Db.Files (StoredFile (..), Unrendered (..), currentPdf, servedPdf, savePdf, saveAnnotations, unrendered, saveRendered, markUnrenderable, removePdf, referencedHashes) where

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

saveAnnotations :: UserId -> Int64 -> Text -> Text -> Int64 -> Session ()
saveAnnotations (UserId userId) paperId annotates sha256 size =
  Session.statement
    (userId, paperId, sha256, size, annotates)
    [resultlessStatement|
      insert into paper_files (user_id, paper_id, kind, sha256, size, source, annotates)
      values ($1 :: int8, $2 :: int8, 'remarkable', $3 :: text, $4 :: int8, 'remarkable', $5 :: text)
      on conflict (user_id, paper_id, kind) do update
      set sha256 = excluded.sha256, size = excluded.size, annotates = excluded.annotates, rendered = null, render_failed = false,
          added_at = now(), revision = nextval('paper_file_revisions'), deleted = false
    |]

servedPdf :: UserId -> Int64 -> Session (Maybe Text)
servedPdf (UserId userId) paperId =
  Session.statement
    (userId, paperId)
    [maybeStatement|
      select coalesce(a.rendered, f.sha256) :: text
      from paper_files f
      left join paper_files a on a.user_id = f.user_id and a.paper_id = f.paper_id and a.kind = 'remarkable'
        and not a.deleted and a.annotates = f.sha256
      where f.user_id = $1 :: int8 and f.paper_id = $2 :: int8 and f.kind = 'pdf' and not f.deleted
    |]

data Unrendered = Unrendered
  { userId :: UserId,
    paperId :: Int64,
    annotations :: Text,
    pdf :: Text
  }

unrendered :: Int -> Session [Unrendered]
unrendered limit =
  map (\(userId, paperId, annotations, pdf) -> Unrendered {userId = UserId userId, paperId, annotations, pdf}) . toList
    <$> Session.statement
      (fromIntegral limit)
      [vectorStatement|
        select a.user_id :: int8, a.paper_id :: int8, a.sha256 :: text, f.sha256 :: text
        from paper_files a
        join paper_files f on f.user_id = a.user_id and f.paper_id = a.paper_id and f.kind = 'pdf'
          and not f.deleted and f.sha256 = a.annotates
        where a.kind = 'remarkable' and not a.deleted and a.rendered is null and not a.render_failed
        order by a.added_at
        limit $1 :: int4
      |]

markUnrenderable :: Unrendered -> Session ()
markUnrenderable job =
  Session.statement
    (case job.userId of UserId u -> u, job.paperId, job.annotations)
    [resultlessStatement|
      update paper_files set render_failed = true
      where user_id = $1 :: int8 and paper_id = $2 :: int8 and kind = 'remarkable' and sha256 = $3 :: text
    |]

-- Only onto the annotations it was drawn from, which a newer upload replaces.
saveRendered :: Unrendered -> Text -> Session ()
saveRendered job rendered =
  Session.statement
    (case job.userId of UserId u -> u, job.paperId, job.annotations, rendered)
    [resultlessStatement|
      update paper_files set rendered = $4 :: text
      where user_id = $1 :: int8 and paper_id = $2 :: int8 and kind = 'remarkable' and sha256 = $3 :: text
    |]

-- Kept as a deleted row, so devices learn it is gone.
removePdf :: UserId -> Int64 -> Session Bool
removePdf (UserId userId) paperId =
  (> 0)
    <$> Session.statement
      (userId, paperId)
      [rowsAffectedStatement|
        update paper_files set deleted = true, revision = nextval('paper_file_revisions')
        where user_id = $1 :: int8 and paper_id = $2 :: int8 and kind = 'pdf' and not deleted
      |]

referencedHashes :: Session [Text]
referencedHashes =
  toList
    <$> Session.statement
      ()
      [vectorStatement|
        select sha256 :: text from paper_files where not deleted
        union select rendered :: text from paper_files where not deleted and rendered is not null
      |]
