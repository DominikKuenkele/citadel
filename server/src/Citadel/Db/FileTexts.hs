{-# LANGUAGE QuasiQuotes #-}

module Citadel.Db.FileTexts (unextracted, saveText, textOf, forgetUnreferenced) where

import Data.Foldable (toList)
import Data.Text (Text)
import Hasql.Session (Session)
import Hasql.Session qualified as Session
import Hasql.TH (maybeStatement, resultlessStatement, vectorStatement)

-- Stored PDFs no text was taken from yet.
unextracted :: Int -> Session [Text]
unextracted limit =
  toList
    <$> Session.statement
      (fromIntegral limit)
      [vectorStatement|
        select distinct f.sha256 :: text from paper_files f
        where not f.deleted and not exists (select from file_texts t where t.sha256 = f.sha256)
        limit $1 :: int4
      |]

-- Nothing for a file without a text layer, which isn't tried again.
saveText :: Text -> Maybe Text -> Session ()
saveText sha256 text =
  Session.statement
    (sha256, text)
    [resultlessStatement|
      insert into file_texts (sha256, text, failed) values ($1 :: text, coalesce($2 :: text?, ''), $2 :: text? is null)
      on conflict (sha256) do update set text = excluded.text, failed = excluded.failed, extracted_at = now()
    |]

-- Just Nothing for a file whose text couldn't be taken.
textOf :: Text -> Session (Maybe (Maybe Text))
textOf sha256 =
  fmap (\(text, failed) -> if failed then Nothing else Just text)
    <$> Session.statement sha256 [maybeStatement| select text :: text, failed :: bool from file_texts where sha256 = $1 :: text |]

forgetUnreferenced :: Session ()
forgetUnreferenced =
  Session.statement
    ()
    [resultlessStatement| delete from file_texts t where not exists (select from paper_files f where f.sha256 = t.sha256 and not f.deleted) |]
