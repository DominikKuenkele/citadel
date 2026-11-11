{-# LANGUAGE QuasiQuotes #-}

module Citadel.Db.VenueAliases (cooccurrences, current, replaceLearned, mergeInto, removeManual) where

import Citadel.Domain.Venue (Alias (..), Cooccurrence (..))
import Data.Foldable (toList)
import Data.Text (Text)
import Data.Vector qualified as Vector
import Hasql.Session (Session)
import Hasql.Session qualified as Session
import Hasql.TH (resultlessStatement, rowsAffectedStatement, vectorStatement)
import Hasql.Transaction qualified as Transaction
import Hasql.Transaction.Sessions qualified as Transaction

-- Anthology papers carry their venue in their id, so they tell which Anthology venue a
-- source's venue stands for. Outside the Anthology, Semantic Scholar's name names the venue,
-- so papers both sources place tell which one an OpenAlex source stands for, counted by the
-- name's alias so they agree with the Anthology papers of the same source.
cooccurrences :: Session [Cooccurrence]
cooccurrences = do
  rows <-
    Session.statement
      ()
      [vectorStatement|
        select source :: text, source_id :: text, venue :: text, papers :: int8 from (
          select 's2' as source, s2_venue as source_id, venue_key as venue, count(*) as papers
          from papers where acl_id is not null and s2_venue is not null and venue_key is not null
          group by s2_venue, venue_key
          union all
          select 'openalex', oa_source_id, venue_key, count(*)
          from papers where acl_id is not null and oa_source_id is not null and venue_key is not null
          group by oa_source_id, venue_key
          union all
          select 'openalex', p.oa_source_id, coalesce(a.venue, p.s2_venue), count(*)
          from papers p left join venue_aliases a on a.source = 's2' and a.source_id = p.s2_venue
          where p.acl_id is null and p.oa_source_id is not null and p.s2_venue is not null
          group by p.oa_source_id, coalesce(a.venue, p.s2_venue)
        ) as counted
      |]
  pure [Cooccurrence {source, sourceId, venue, papers = fromIntegral papers} | (source, sourceId, venue, papers) <- toList rows]

current :: Session [(Text, Text, Text)]
current = toList <$> Session.statement () [vectorStatement| select source :: text, source_id :: text, venue :: text from venue_aliases |]

replaceLearned :: [Alias] -> Session ()
replaceLearned aliases = Transaction.transaction Transaction.ReadCommitted Transaction.Write $ do
  Transaction.statement () [resultlessStatement| delete from venue_aliases where not manual |]
  Transaction.statement
    ( Vector.fromList (map (.source) aliases),
      Vector.fromList (map (.sourceId) aliases),
      Vector.fromList (map (.venue) aliases),
      Vector.fromList (map (fromIntegral . (.papers)) aliases),
      Vector.fromList (map (.share) aliases)
    )
    [resultlessStatement|
      insert into venue_aliases (source, source_id, venue, papers, share)
      select * from unnest($1 :: text[], $2 :: text[], $3 :: text[], $4 :: int4[], $5 :: float8[])
      on conflict (source, source_id) do nothing
    |]

mergeInto :: Text -> Text -> Session [(Text, Text)]
mergeInto venue target =
  toList
    <$> Session.statement
      (venue, target)
      [vectorStatement|
        insert into venue_aliases (source, source_id, venue, papers, share, manual)
        select distinct on (source, source_id) source, source_id, $2 :: text, papers, 1, true from (
          select 's2' as source, s2_venue as source_id, count(*) :: int4 as papers
          from papers where acl_id is null and s2_venue = $1 :: text
          group by s2_venue
          union all
          select source, source_id, papers from venue_aliases where venue = $1 :: text
          union all
          select 'openalex', oa_source_id, count(*) :: int4
          from papers where acl_id is null and venue_key = $1 :: text and s2_venue is null and oa_source_id is not null
          group by oa_source_id
        ) as sources
        order by source, source_id
        on conflict (source, source_id) do update
        set venue = excluded.venue, papers = excluded.papers, share = 1, manual = true, learned_at = now()
        returning source :: text, source_id :: text
      |]

removeManual :: Text -> Text -> Session Bool
removeManual source sourceId =
  (> 0)
    <$> Session.statement
      (source, sourceId)
      [rowsAffectedStatement| delete from venue_aliases where source = $1 :: text and source_id = $2 :: text and manual |]
