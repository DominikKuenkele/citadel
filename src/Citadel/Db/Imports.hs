{-# LANGUAGE QuasiQuotes #-}

module Citadel.Db.Imports (matchingPapers, insertImported, saveEntry, requestMerge) where

import Citadel.Domain.AclId (aclIdText)
import Citadel.Domain.ArxivId (arxivIdText)
import Citadel.Domain.Import (ImportedPaper (..))
import Citadel.Domain.Paper (DatePrecision (..))
import Citadel.Domain.User (UserId (..))
import Data.Foldable (toList)
import Data.Int (Int64)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Vector qualified as Vector
import Hasql.Session (Session)
import Hasql.Session qualified as Session
import Hasql.TH (resultlessStatement, singletonStatement, vectorStatement)

-- The papers with the entry's Anthology id, arXiv id or DOI, in that order, each with
-- whether it has an arXiv id and an Anthology id.
matchingPapers :: ImportedPaper -> Session [(Int64, Bool, Bool)]
matchingPapers p =
  toList
    <$> Session.statement
      (aclIdText <$> p.aclId, arxivIdText <$> p.arxivId, p.doi)
      [vectorStatement|
        select id :: int8, (arxiv_id is not null) :: bool, (acl_id is not null) :: bool from (
          select id, arxiv_id, acl_id, 1 as rank from papers where acl_id = $1 :: text?
          union all select id, arxiv_id, acl_id, 2 from papers where arxiv_id = $2 :: text?
          union all select id, arxiv_id, acl_id, 3 from papers where doi = $3 :: text?
        ) as found
        group by id, arxiv_id, acl_id order by min(rank), id
      |]

-- The duplicates are merged into the kept paper with the next merge.
requestMerge :: Int64 -> [Int64] -> Session ()
requestMerge keep dups =
  Session.statement
    (keep, Vector.fromList dups)
    [resultlessStatement| insert into merge_requests (dup_id, keep_id) select unnest($2 :: int8[]), $1 :: int8 on conflict do nothing |]

-- A paper only the import knows; the workers look it up and embed it like any other.
insertImported :: ImportedPaper -> Session Int64
insertImported p =
  Session.statement
    ( aclIdText <$> p.aclId,
      arxivIdText <$> p.arxivId,
      p.doi,
      p.title,
      fromMaybe "" p.abstract,
      Vector.fromList p.authors,
      p.venue,
      p.publishedOn,
      case p.precision of
        DayPrecision -> "day"
        MonthPrecision -> "month"
        YearPrecision -> "year"
    )
    [singletonStatement|
      insert into papers (acl_id, arxiv_id, doi, title, abstract, authors, venue, published_on, date_precision, imported)
      values ($1 :: text?, $2 :: text?, $3 :: text?, $4 :: text, $5 :: text, $6 :: text[], $7 :: text?, $8 :: date, $9 :: text, true)
      returning id :: int8
    |]

-- The user's entry, replacing one imported before.
saveEntry :: UserId -> Int64 -> Text -> Session ()
saveEntry (UserId userId) paperId bibtex =
  Session.statement
    (userId, paperId, Text.strip bibtex)
    [resultlessStatement|
      insert into imported_entries (user_id, paper_id, bibtex) values ($1 :: int8, $2 :: int8, $3 :: text)
      on conflict (user_id, paper_id) do update set bibtex = excluded.bibtex, imported_at = now()
    |]
