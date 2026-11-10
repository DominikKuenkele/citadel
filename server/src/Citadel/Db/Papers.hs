{-# LANGUAGE QuasiQuotes #-}

module Citadel.Db.Papers
  ( Stats (..),
    Progress (..),
    Readiness (..),
    stats,
    insertPapers,
    insertAnthologyPapers,
    insertVenuePapers,
    mergeDuplicates,
    findPaper,
    unenrichedPaper,
    countUnembedded,
    unembedded,
    unembeddedPaper,
    saveEmbeddings,
    countDueForLookup,
    dueForLookup,
    markLookedUp,
    refreshDerived,
    paperIdsAfter,
    atSourceVenues,
    OpenAlexRow (..),
    countDueForOpenAlex,
    dueForOpenAlex,
    markOpenAlexLookedUp,
    saveOpenAlex,
    linkOpenAlex,
    saveEnrichments,
    countDueForRefresh,
    dueForRefresh,
    saveCitations,
    Search (..),
    signals,
    librarySignals,
    collectionScale,
    papersByIds,
    nearestPapers,
    visiblePapers,
    citedPapers,
  )
where

import Citadel.Domain.AclId (aclIdText, parseAclId)
import Citadel.Domain.ArxivId (arxivIdText, parseArxivId)
import Citadel.Domain.BibTeX (CitedPaper (..))
import Citadel.Domain.Library (Entry (..), parseStatus)
import Citadel.Domain.Paper (AnthologyPaper (..), ArxivPaper (..), Citations (..), DatePrecision (..), Derived (..), Enrichment (..), PaperIds (..), PaperRef (..), Reported (..), StoredPaper (..), VenuePaper (..), derive)
import Citadel.Domain.Scoring (Scale (..), Signals (..), Similarity (..), citationRate)
import Citadel.Domain.Topic (Polarity, parsePolarity)
import Citadel.Domain.User (UserId (..))
import Citadel.Domain.Venue (parseTier)
import Control.Monad (join)
import Data.Foldable (toList)
import Data.Int (Int32, Int64)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (Day)
import Data.Vector (Vector)
import Data.Vector qualified as Vector
import Hasql.Session (Session)
import Hasql.Session qualified as Session
import Hasql.TH (maybeStatement, resultlessStatement, singletonStatement, vectorStatement)
import Hasql.Transaction qualified as Transaction
import Hasql.Transaction.Sessions qualified as Transaction

data Stats = Stats
  { papers :: Int64,
    fromArxiv :: Int64,
    fromAnthology :: Int64,
    fromVenuesOnly :: Int64,
    latestArxiv :: Maybe Day,
    latestAnthology :: Maybe Day,
    readiness :: Readiness,
    embedding :: Progress,
    semanticScholar :: Progress,
    openAlex :: Progress,
    citations :: Progress
  }

-- Where every paper stands in one process; the counts add up to all papers. A process
-- uses only the states that apply to it, e.g. embedding retries nothing later.
data Progress = Progress
  { done :: Int64,
    retryLater :: Int64,
    due :: Int64,
    notApplicable :: Int64
  }

-- What ranking can use of every paper: the embedding for its topic fit, and data from
-- either source for its citations and author reputation. The counts add up to all papers.
data Readiness = Readiness
  { ready :: Int64,
    embeddedOnly :: Int64,
    knownOnly :: Int64,
    neither :: Int64
  }

-- An embedding counts as done only if it came from the embedder's current model; without
-- it known, any embedding does.
stats :: Maybe Text -> Session Stats
stats currentModel = do
  (papers, fromArxiv, fromAnthology, fromVenuesOnly, latestArxiv, latestAnthology, embedded, s2Found, s2Later, oaFound, oaLater, oaImpossible, refreshed, s2Unknown, ready, embeddedOnly, knownOnly) <-
    Session.statement
      currentModel
      [singletonStatement|
        select count(*) :: int8,
               count(arxiv_id) :: int8,
               count(acl_id) :: int8,
               count(*) filter (where arxiv_id is null and acl_id is null) :: int8,
               max(published_on) filter (where arxiv_id is not null) :: date?,
               max(published_on) filter (where acl_id is not null) :: date?,
               count(*) filter (where current_embedding) :: int8,
               count(enriched_at) :: int8,
               count(*) filter (where enriched_at is null and looked_up_at > now() - interval '1 day') :: int8,
               count(oa_work_id) :: int8,
               count(*) filter (where oa_work_id is null and (arxiv_id is not null or doi is not null) and oa_looked_up_at > now() - interval '1 day') :: int8,
               count(*) filter (where oa_work_id is null and arxiv_id is null and doi is null) :: int8,
               count(*) filter (where enriched_at is not null and coalesce(refreshed_at, enriched_at) >= now() - interval '1 day') :: int8,
               count(*) filter (where enriched_at is null) :: int8,
               count(*) filter (where current_embedding and known) :: int8,
               count(*) filter (where current_embedding and not known) :: int8,
               count(*) filter (where not current_embedding and known) :: int8
        from (
          select p.*,
                 (e.paper_id is not null and ($1 :: text? is null or e.model = $1 :: text?)) as current_embedding,
                 (enriched_at is not null or oa_work_id is not null) as known
          from papers p left join paper_embeddings e on e.paper_id = p.id
        ) as papers
      |]
  let progress done retryLater notApplicable = Progress {done, retryLater, notApplicable, due = papers - done - retryLater - notApplicable}
  pure
    Stats
      { papers,
        fromArxiv,
        fromAnthology,
        fromVenuesOnly,
        latestArxiv,
        latestAnthology,
        readiness = Readiness {ready, embeddedOnly, knownOnly, neither = papers - ready - embeddedOnly - knownOnly},
        embedding = progress embedded 0 0,
        semanticScholar = progress s2Found s2Later 0,
        openAlex = progress oaFound oaLater oaImpossible,
        citations = progress refreshed 0 s2Unknown
      }

-- One statement per batch keeps a full backfill at a few hundred round trips.
-- Author lists travel as one string per paper because arrays of arrays can't be unnested.
-- Re-harvested records update the stored paper, e.g. a new version's title or a comment
-- like "Accepted at ACL"; the count is of new papers only. A date only ever moves earlier:
-- the first version's date stays, and so does an earlier Anthology date.
insertPapers :: [ArxivPaper] -> Session Int64
insertPapers batch =
  Session.statement
    ( Vector.fromList (map (arxivIdText . (.arxivId)) batch),
      Vector.fromList (map (.title) batch),
      Vector.fromList (map (.abstract) batch),
      Vector.fromList (map (Text.intercalate authorSeparator . (.authors)) batch),
      Vector.fromList (map (.comment) batch),
      Vector.fromList (map (.publishedOn) batch)
    )
    [singletonStatement|
      with upserted as (
        insert into papers (arxiv_id, title, abstract, authors, comment, published_on)
        select distinct on (arxiv_id) arxiv_id, title, abstract, string_to_array(authors, chr(31)), comment, published_on
        from unnest($1 :: text[], $2 :: text[], $3 :: text[], $4 :: text[], $5 :: text?[], $6 :: date[])
          as batch (arxiv_id, title, abstract, authors, comment, published_on)
        on conflict (arxiv_id) do update
          set title = excluded.title, abstract = excluded.abstract, authors = excluded.authors, comment = excluded.comment, imported = false,
              published_on = least(papers.published_on, excluded.published_on),
              date_precision = case when excluded.published_on < papers.published_on then 'day' else papers.date_precision end
          where (papers.title, papers.abstract, papers.authors, papers.comment, papers.imported, least(papers.published_on, excluded.published_on))
            is distinct from (excluded.title, excluded.abstract, excluded.authors, excluded.comment, false, papers.published_on)
        returning xmax = 0 as inserted
      )
      select count(*) filter (where inserted) :: int8 from upserted
    |]

authorSeparator :: Text
authorSeparator = Text.singleton '\x1f'

-- Corrections in the dump update the stored paper. One merged into its arXiv version
-- only takes the Anthology venue, keeping the preprint's title and abstract, and its date
-- unless the Anthology's lies wholly before it.
-- The ids of new and changed papers, and whether each is new.
insertAnthologyPapers :: [AnthologyPaper] -> Session [(Int64, Bool)]
insertAnthologyPapers batch =
  toList
    <$> Session.statement
      ( Vector.fromList (map (aclIdText . (.aclId)) batch),
        Vector.fromList (map (.doi) batch),
        Vector.fromList (map (.title) batch),
        Vector.fromList (map (fromMaybe "" . (.abstract)) batch),
        Vector.fromList (map (Text.intercalate authorSeparator . (.authors)) batch),
        Vector.fromList (map (.venue) batch),
        Vector.fromList (map (.publishedOn) batch),
        Vector.fromList (map (precisionText . (.precision)) batch),
        Vector.fromList (map (.bibtex) batch)
      )
      [vectorStatement|
        insert into papers (acl_id, doi, title, abstract, authors, venue, published_on, date_precision, acl_bibtex)
        select distinct on (acl_id) acl_id, doi, title, abstract, string_to_array(authors, chr(31)), venue, published_on, date_precision, acl_bibtex
        from unnest($1 :: text[], $2 :: text?[], $3 :: text[], $4 :: text[], $5 :: text[], $6 :: text?[], $7 :: date[], $8 :: text[], $9 :: text[])
          as batch (acl_id, doi, title, abstract, authors, venue, published_on, date_precision, acl_bibtex)
        on conflict (acl_id) do update
          set doi = coalesce(excluded.doi, papers.doi),
              acl_bibtex = excluded.acl_bibtex,
              imported = false,
              title = case when papers.arxiv_id is null then excluded.title else papers.title end,
              abstract = case when papers.arxiv_id is null then excluded.abstract else papers.abstract end,
              authors = case when papers.arxiv_id is null then excluded.authors else papers.authors end,
              published_on = case when papers.arxiv_id is null or wholly_before(excluded.published_on, excluded.date_precision, papers.published_on) then excluded.published_on else papers.published_on end,
              date_precision = case when papers.arxiv_id is null or wholly_before(excluded.published_on, excluded.date_precision, papers.published_on) then excluded.date_precision else papers.date_precision end,
              venue = excluded.venue
          where (papers.imported, papers.doi, papers.venue, papers.acl_bibtex, papers.title, papers.abstract, papers.authors, papers.published_on, papers.date_precision)
            is distinct from (
              false,
              coalesce(excluded.doi, papers.doi),
              excluded.venue,
              excluded.acl_bibtex,
              case when papers.arxiv_id is null then excluded.title else papers.title end,
              case when papers.arxiv_id is null then excluded.abstract else papers.abstract end,
              case when papers.arxiv_id is null then excluded.authors else papers.authors end,
              case when papers.arxiv_id is null or wholly_before(excluded.published_on, excluded.date_precision, papers.published_on) then excluded.published_on else papers.published_on end,
              case when papers.arxiv_id is null or wholly_before(excluded.published_on, excluded.date_precision, papers.published_on) then excluded.date_precision else papers.date_precision end
            )
        returning id :: int8, (xmax = 0) :: bool
    |]

-- Matched against everything stored: a paper is new only if neither its corpus id nor
-- its arXiv or Anthology id nor its DOI is known, so venue papers never duplicate imported
-- ones. Returns the ids of the new papers.
insertVenuePapers :: [VenuePaper] -> Session [Int64]
insertVenuePapers batch =
  toList
    <$> Session.statement
      ( Vector.fromList (map (.corpusId) batch),
        Vector.fromList (map (fmap arxivIdText . (.arxivId)) batch),
        Vector.fromList (map (fmap aclIdText . (.aclId)) batch),
        Vector.fromList (map (.doi) batch),
        Vector.fromList (map (.title) batch),
        Vector.fromList (map (fromMaybe "" . (.abstract)) batch),
        Vector.fromList (map (Text.intercalate authorSeparator . (.authors)) batch),
        Vector.fromList (map (.venue) batch),
        Vector.fromList (map (.publishedOn) batch),
        Vector.fromList (map (precisionText . (.precision)) batch)
      )
      [vectorStatement|
      with batch as (
        select * from unnest($1 :: int8[], $2 :: text?[], $3 :: text?[], $4 :: text?[], $5 :: text[], $6 :: text[], $7 :: text[], $8 :: text[], $9 :: date[], $10 :: text[])
          as batch (corpus_id, arxiv_id, acl_id, doi, title, abstract, authors, venue, published_on, date_precision)
      ),
      shared as (
        update papers p set imported = false from batch
        where p.imported and (p.s2_corpus_id = batch.corpus_id or p.arxiv_id = batch.arxiv_id or p.acl_id = batch.acl_id or p.doi = batch.doi)
      )
      insert into papers (s2_corpus_id, arxiv_id, acl_id, doi, title, abstract, authors, venue, s2_venue, published_on, date_precision)
      select corpus_id, arxiv_id, acl_id, doi, title, abstract, string_to_array(authors, chr(31)), venue, venue, published_on, date_precision
      from batch
      where not exists (
        select 1 from papers p
        where p.s2_corpus_id = batch.corpus_id or p.arxiv_id = batch.arxiv_id or p.acl_id = batch.acl_id or p.doi = batch.doi
      )
      on conflict do nothing
      returning id :: int8
    |]

-- Semantic Scholar gives a preprint and its published version the same corpus id, so a
-- paper without an arXiv id that shares one with an arXiv paper is the same paper. It is
-- folded into the arXiv paper, which keeps the earlier date and the preprint's abstract
-- but takes over the Anthology id and venue. Seeds, files (a live one winning over a removed
-- one), imported entries and citation keys move along, and a user's library entries for all
-- versions become one, grouped first since several duplicates can merge into
-- one paper at once: read if any version was read, starred if any was, every distinct note,
-- and the kept version's citation key, or else a removed one's, so \cite keeps working.
-- Pairs known otherwise wait in merge_requests and are merged the same way.
-- One statement, so the move and the delete happen together. Pairs are matched by two
-- joins rather than one on either id, since an OR keeps Postgres from hash joining.
mergeDuplicates :: Transaction.Transaction [Int64]
mergeDuplicates =
  toList
    <$> Transaction.statement
      ()
      [vectorStatement|
      with matches as (
        select dup.id as dup_id, keep.id as keep_id
        from papers dup join papers keep on keep.s2_corpus_id = dup.s2_corpus_id and keep.arxiv_id is not null
        where dup.arxiv_id is null
        union all
        select dup.id, keep.id
        from papers dup join papers keep on keep.oa_work_id = dup.oa_work_id and keep.arxiv_id is not null
        where dup.arxiv_id is null
        union all
        select dup_id, keep_id from merge_requests
      ),
      pairs as (
        select distinct on (matches.dup_id) matches.dup_id, matches.keep_id, dup.acl_id, dup.doi, dup.venue, dup.acl_bibtex, dup.imported,
               dup.published_on, dup.date_precision
        from matches join papers dup on dup.id = matches.dup_id
        order by matches.dup_id, matches.keep_id
      ),
      moved_seeds as (
        insert into topic_seeds (topic_id, paper_id, polarity, created_at)
        select s.topic_id, pairs.keep_id, s.polarity, s.created_at
        from topic_seeds s join pairs on s.paper_id = pairs.dup_id
        on conflict do nothing
      ),
      moved_entries as (
        insert into library_entries (user_id, paper_id, status, starred, added_at)
        select e.user_id, pairs.keep_id,
               case when bool_or(e.status = 'read') then 'read' else max(e.status) end,
               bool_or(e.starred), min(e.added_at)
        from library_entries e join pairs on e.paper_id = pairs.dup_id
        group by e.user_id, pairs.keep_id
        on conflict (user_id, paper_id) do update
        set status = case when 'read' in (library_entries.status, excluded.status) then 'read'
                          else coalesce(library_entries.status, excluded.status) end,
            starred = library_entries.starred or excluded.starred,
            added_at = least(library_entries.added_at, excluded.added_at)
      ),
      moved_files as (
        insert into paper_files (user_id, paper_id, kind, sha256, size, source, detail, added_at, deleted)
        select distinct on (f.user_id, pairs.keep_id, f.kind)
               f.user_id, pairs.keep_id, f.kind, f.sha256, f.size, f.source, f.detail, f.added_at, f.deleted
        from paper_files f join pairs on f.paper_id = pairs.dup_id
        order by f.user_id, pairs.keep_id, f.kind, f.deleted, f.added_at desc
        on conflict (user_id, paper_id, kind) do update
        set sha256 = excluded.sha256, size = excluded.size, source = excluded.source, detail = excluded.detail,
            added_at = excluded.added_at, deleted = false, revision = nextval('paper_file_revisions')
        where paper_files.deleted and not excluded.deleted
      ),
      moved_imports as (
        insert into imported_entries (user_id, paper_id, bibtex, imported_at)
        select distinct on (i.user_id, pairs.keep_id) i.user_id, pairs.keep_id, i.bibtex, i.imported_at
        from imported_entries i join pairs on i.paper_id = pairs.dup_id
        order by i.user_id, pairs.keep_id, i.imported_at desc
        on conflict (user_id, paper_id) do nothing
      ),
      moved_keys as (
        insert into citation_keys (user_id, paper_id, key)
        select k.user_id, pairs.keep_id, min(k.key) from citation_keys k join pairs on k.paper_id = pairs.dup_id
        group by k.user_id, pairs.keep_id
        on conflict (user_id, paper_id) do nothing
      ),
      moved_groups as (
        insert into entry_groups (user_id, paper_id, group_id)
        select g.user_id, pairs.keep_id, g.group_id from entry_groups g join pairs on g.paper_id = pairs.dup_id
        on conflict do nothing
      ),
      removed as (
        delete from papers using pairs where papers.id = pairs.dup_id
        returning pairs.keep_id, pairs.acl_id, pairs.doi, pairs.venue, pairs.acl_bibtex, pairs.imported, pairs.published_on, pairs.date_precision
      )
      update papers
      set acl_id = coalesce(papers.acl_id, removed.acl_id),
          doi = coalesce(papers.doi, removed.doi),
          venue = coalesce(removed.venue, papers.venue),
          acl_bibtex = coalesce(removed.acl_bibtex, papers.acl_bibtex),
          published_on = case when wholly_before(removed.published_on, removed.date_precision, papers.published_on) then removed.published_on else papers.published_on end,
          date_precision = case when wholly_before(removed.published_on, removed.date_precision, papers.published_on) then removed.date_precision else papers.date_precision end,
          imported = papers.imported and not exists (select from removed r where r.keep_id = papers.id and not r.imported)
      from removed
      where papers.id = removed.keep_id
      returning papers.id :: int8
    |]

precisionText :: DatePrecision -> Text
precisionText = \case
  DayPrecision -> "day"
  MonthPrecision -> "month"
  YearPrecision -> "year"

parsePrecision :: Text -> DatePrecision
parsePrecision = \case
  "month" -> MonthPrecision
  "year" -> YearPrecision
  _ -> DayPrecision

findPaper :: PaperRef -> Session (Maybe Int64)
findPaper = \case
  ByArxiv arxivId -> Session.statement (arxivIdText arxivId) [maybeStatement| select id :: int8 from papers where arxiv_id = $1 :: text |]
  ByAcl aclId -> Session.statement (aclIdText aclId) [maybeStatement| select id :: int8 from papers where acl_id = $1 :: text |]

-- How to look a paper up on Semantic Scholar, if it isn't enriched yet.
-- A paper as Semantic Scholar is asked about it, if it isn't enriched yet.
unenrichedPaper :: Int64 -> Session (Maybe (Int64, PaperIds, Maybe Text))
unenrichedPaper paperId = do
  row <-
    Session.statement
      paperId
      [maybeStatement| select arxiv_id :: text?, acl_id :: text?, s2_corpus_id :: int8?, doi :: text? from papers where id = $1 :: int8 and enriched_at is null |]
  pure ((\(arxivId, aclId, corpusId, doi) -> (paperId, paperIds arxivId aclId corpusId, doi)) <$> row)

-- A paper whose vector came from another model than the given one counts as unembedded,
-- so a model change re-embeds everything instead of mixing old and new vectors.
countUnembedded :: Text -> Session Int64
countUnembedded model =
  Session.statement
    model
    [singletonStatement|
      select count(*) :: int8 from papers p
      where not exists (select from paper_embeddings e where e.paper_id = p.id and e.model = $1 :: text)
    |]

-- Newest first, so new papers rank by topic before the backlog of older ones is done.
unembedded :: Text -> Int32 -> Session [(Int64, Text, Text)]
unembedded model limit =
  toList
    <$> Session.statement
      (model, limit)
      [vectorStatement|
        select p.id :: int8, p.title :: text, p.abstract :: text from papers p
        where not exists (select from paper_embeddings e where e.paper_id = p.id and e.model = $1 :: text)
        order by p.published_on desc, p.id desc limit $2 :: int4
      |]

unembeddedPaper :: Text -> Int64 -> Session (Maybe (Int64, Text, Text))
unembeddedPaper model paperId =
  Session.statement
    (model, paperId)
    [maybeStatement|
      select p.id :: int8, p.title :: text, p.abstract :: text from papers p
      where p.id = $2 :: int8 and not exists (select from paper_embeddings e where e.paper_id = p.id and e.model = $1 :: text)
    |]

saveEmbeddings :: Text -> [(Int64, [Float])] -> Transaction.Transaction ()
saveEmbeddings model batch =
  Transaction.statement
    (model, Vector.fromList (map fst batch), Vector.fromList (map (vectorLiteral . snd) batch))
    [resultlessStatement|
      insert into paper_embeddings (paper_id, model, embedding)
      select batch.id, $1 :: text, batch.embedding :: vector
      from unnest($2 :: int8[], $3 :: text[]) as batch (id, embedding)
      where exists (select from papers where papers.id = batch.id)
      on conflict (paper_id) do update set model = excluded.model, embedding = excluded.embedding
    |]

-- Papers not enriched yet that weren't asked about within the last day. Paging by id
-- instead of always taking the first pending papers keeps papers S2 doesn't know from
-- blocking everything behind them.
countDueForLookup :: Session Int64
countDueForLookup =
  Session.statement
    ()
    [singletonStatement|
      select count(*) :: int8 from papers
      where enriched_at is null and (looked_up_at is null or looked_up_at < now() - interval '1 day')
    |]

dueForLookup :: Int64 -> Int32 -> Session [(Int64, (PaperIds, Maybe Text))]
dueForLookup after limit = do
  rows <-
    Session.statement
      (after, limit)
      [vectorStatement|
        select id :: int8, arxiv_id :: text?, acl_id :: text?, s2_corpus_id :: int8?, doi :: text? from papers
        where enriched_at is null and (looked_up_at is null or looked_up_at < now() - interval '1 day')
          and id > $1 :: int8
        order by id limit $2 :: int4
      |]
  pure [(paperId, (paperIds arxivId aclId corpusId, doi)) | (paperId, arxivId, aclId, corpusId, doi) <- toList rows]

-- Recomputes the values ranking uses from what both sources report, after either changed.
-- The rows stay locked while the derived values are computed, so two sources saving the
-- same papers at once can't overwrite each other's update; locking in id order keeps two
-- refreshes from deadlocking.
refreshDerived :: [Int64] -> Session ()
refreshDerived [] = pure ()
refreshDerived ids = Transaction.transaction Transaction.ReadCommitted Transaction.Write $ do
  aliases <- Map.fromList . map (\(source, key, venue) -> ((source, key), venue)) . toList <$> Transaction.statement () [vectorStatement| select source :: text, source_id :: text, venue :: text from venue_aliases |]
  rows <-
    Transaction.statement
      (Vector.fromList ids)
      [vectorStatement|
        select id :: int8, acl_id :: text?, venue :: text?,
               s2_citation_count :: int4?, s2_author_h_indexes :: int4?[]?, s2_venue :: text?,
               oa_citation_count :: int4?, oa_author_h_indexes :: int4?[]?, oa_venue :: text?, oa_source_id :: text?
        from papers where id = any ($1 :: int8[]) order by id for update
      |]
  let derived =
        [ (paperId, derive aliases (aclId >>= parseAclId) proceedings (Reported s2Citations (hIndexList s2HIndexes) s2Venue Nothing) (Reported oaCitations (hIndexList oaHIndexes) oaVenue oaSource))
        | (paperId, aclId, proceedings, s2Citations, s2HIndexes, s2Venue, oaCitations, oaHIndexes, oaVenue, oaSource) <- toList rows
        ]
  Transaction.statement
    ( Vector.fromList (map fst derived),
      Vector.fromList (map ((.citationCount) . snd) derived),
      Vector.fromList (map (fmap intArrayLiteral . (.authorHIndexes) . snd) derived),
      Vector.fromList (map ((.authorReputation) . snd) derived),
      Vector.fromList (map ((.venueKey) . snd) derived)
    )
    [resultlessStatement|
      update papers
      set citation_count = d.citation_count,
          author_h_indexes = d.author_h_indexes :: int4[],
          author_reputation = d.author_reputation,
          venue_key = d.venue_key
      from unnest($1 :: int8[], $2 :: int4?[], $3 :: text?[], $4 :: float8?[], $5 :: text?[])
        as d (id, citation_count, author_h_indexes, author_reputation, venue_key)
      where papers.id = d.id
        and (papers.citation_count, papers.author_h_indexes, papers.author_reputation, papers.venue_key)
          is distinct from (d.citation_count, d.author_h_indexes :: int4[], d.author_reputation, d.venue_key)
    |]

paperIdsAfter :: Int64 -> Int32 -> Session [Int64]
paperIdsAfter after limit =
  toList
    <$> Session.statement
      (after, limit)
      [vectorStatement| select id :: int8 from papers where id > $1 :: int8 order by id limit $2 :: int4 |]

hIndexList :: Maybe (Vector (Maybe Int32)) -> Maybe [Maybe Int32]
hIndexList = fmap toList

-- Papers outside the Anthology placed at any of the given Semantic Scholar venues (by name)
-- or OpenAlex sources, whose venue key follows those venues' aliases; also at OpenAlex
-- sources aliased to one of the names, which follow the name's alias in turn.
atSourceVenues :: [Text] -> [Text] -> Session [Int64]
atSourceVenues s2Venues oaSources =
  toList
    <$> Session.statement
      (Vector.fromList s2Venues, Vector.fromList oaSources)
      [vectorStatement|
        select id :: int8 from papers
        where acl_id is null
          and (s2_venue = any ($1 :: text[]) or oa_source_id = any ($2 :: text[])
               or oa_source_id in (select source_id from venue_aliases where source = 'openalex' and venue = any ($1 :: text[])))
      |]

-- A paper as OpenAlex is asked about it.
data OpenAlexRow = OpenAlexRow
  { paperId :: Int64,
    ids :: PaperIds,
    doi :: Maybe Text
  }

-- Papers OpenAlex found are asked about again after a week for their citations, ones it
-- didn't after a day; papers with neither an arXiv id nor a DOI can't be looked up.
countDueForOpenAlex :: Session Int64
countDueForOpenAlex =
  Session.statement
    ()
    [singletonStatement|
      select count(*) :: int8 from papers
      where (arxiv_id is not null or doi is not null)
        and (oa_looked_up_at is null
             or oa_looked_up_at < now() - case when oa_work_id is null then interval '1 day' else interval '7 days' end)
    |]

dueForOpenAlex :: Int64 -> Int32 -> Session [(Int64, OpenAlexRow)]
dueForOpenAlex after limit = do
  rows <-
    Session.statement
      (after, limit)
      [vectorStatement|
        select id :: int8, arxiv_id :: text?, acl_id :: text?, s2_corpus_id :: int8?, doi :: text? from papers
        where (arxiv_id is not null or doi is not null)
          and (oa_looked_up_at is null
               or oa_looked_up_at < now() - case when oa_work_id is null then interval '1 day' else interval '7 days' end)
          and id > $1 :: int8
        order by id limit $2 :: int4
      |]
  pure [(paperId, OpenAlexRow {paperId, ids = paperIds arxivId aclId corpusId, doi}) | (paperId, arxivId, aclId, corpusId, doi) <- toList rows]

markOpenAlexLookedUp :: [Int64] -> Session ()
markOpenAlexLookedUp ids =
  Session.statement
    (Vector.fromList ids)
    [resultlessStatement| update papers set oa_looked_up_at = now() where id = any ($1 :: int8[]) |]

-- Per paper: its OpenAlex work, citation count, venue name and source id, and author h-indexes.
saveOpenAlex :: [(Int64, Text, Int32, (Maybe Text, Maybe Text), [Maybe Int32])] -> Session ()
saveOpenAlex batch =
  Session.statement
    ( Vector.fromList [i | (i, _, _, _, _) <- batch],
      Vector.fromList [w | (_, w, _, _, _) <- batch],
      Vector.fromList [c | (_, _, c, _, _) <- batch],
      Vector.fromList [v | (_, _, _, (v, _), _) <- batch],
      Vector.fromList [intArrayLiteral h | (_, _, _, _, h) <- batch],
      Vector.fromList [sid | (_, _, _, (_, sid), _) <- batch]
    )
    [resultlessStatement|
      update papers
      set oa_work_id = batch.work_id, oa_citation_count = batch.citation_count, oa_venue = batch.venue,
          oa_source_id = batch.source_id, oa_author_h_indexes = batch.h_indexes :: int4[]
      from unnest($1 :: int8[], $2 :: text[], $3 :: int4[], $4 :: text?[], $5 :: text[], $6 :: text?[])
        as batch (id, work_id, citation_count, venue, h_indexes, source_id)
      where papers.id = batch.id
    |]

-- OpenAlex files a preprint and its published version as one work, so every stored paper
-- the work's locations point to gets its id, and the merge folds them together. Returns the
-- papers that got one.
linkOpenAlex :: [(Text, Text)] -> [(Text, Text)] -> [(Text, Text)] -> Session [Int64]
linkOpenAlex arxivIds dois aclIds = do
  byArxiv <- link arxivIds [vectorStatement| update papers set oa_work_id = k.work_id from unnest($1 :: text[], $2 :: text[]) as k (work_id, value) where papers.arxiv_id = k.value and papers.oa_work_id is null returning papers.id :: int8 |]
  byDoi <- link dois [vectorStatement| update papers set oa_work_id = k.work_id from unnest($1 :: text[], $2 :: text[]) as k (work_id, value) where papers.doi = k.value and papers.oa_work_id is null returning papers.id :: int8 |]
  byAcl <- link aclIds [vectorStatement| update papers set oa_work_id = k.work_id from unnest($1 :: text[], $2 :: text[]) as k (work_id, value) where papers.acl_id = k.value and papers.oa_work_id is null returning papers.id :: int8 |]
  pure (byArxiv <> byDoi <> byAcl)
  where
    link pairs statement = toList <$> Session.statement (Vector.fromList (map fst pairs), Vector.fromList (map snd pairs)) statement

markLookedUp :: [Int64] -> Session ()
markLookedUp ids =
  Session.statement
    (Vector.fromList ids)
    [resultlessStatement| update papers set looked_up_at = now() where id = any ($1 :: int8[]) |]

-- An Anthology paper that Semantic Scholar names as this paper's ACL version gets its
-- corpus id right away, so the merge folds it in without a lookup of its own.
saveEnrichments :: [(Int64, Enrichment)] -> Session ()
saveEnrichments batch =
  Session.statement
    ( Vector.fromList (map fst batch),
      Vector.fromList (map ((.corpusId) . snd) batch),
      Vector.fromList (map ((.venue) . snd) batch),
      Vector.fromList (map ((.citationCount) . snd) batch),
      Vector.fromList (map (intArrayLiteral . (.authorHIndexes) . snd) batch),
      Vector.fromList (map (fmap aclIdText . (.aclId) . snd) batch)
    )
    [resultlessStatement|
      with batch as (
        select * from unnest($1 :: int8[], $2 :: int8[], $3 :: text?[], $4 :: int4[], $5 :: text[], $6 :: text?[])
          as batch (id, corpus_id, venue, citation_count, author_h_indexes, acl_id)
      ),
      linked as (
        update papers set s2_corpus_id = batch.corpus_id
        from batch
        where papers.acl_id = batch.acl_id and papers.arxiv_id is null and papers.s2_corpus_id is null
          and papers.id not in (select id from batch)
      )
      update papers
      set s2_corpus_id = batch.corpus_id,
          venue = coalesce(papers.venue, batch.venue),
          s2_venue = batch.venue,
          s2_citation_count = batch.citation_count,
          s2_author_h_indexes = batch.author_h_indexes :: int4[],
          enriched_at = now()
      from batch
      where papers.id = batch.id
    |]

countDueForRefresh :: Session Int64
countDueForRefresh =
  Session.statement
    ()
    [singletonStatement|
      select count(*) :: int8 from papers
      where enriched_at is not null and coalesce(refreshed_at, enriched_at) < now() - interval '1 day'
    |]

dueForRefresh :: Int64 -> Int32 -> Session [(Int64, PaperIds)]
dueForRefresh after limit = do
  rows <-
    Session.statement
      (after, limit)
      [vectorStatement|
        select id :: int8, arxiv_id :: text?, acl_id :: text?, s2_corpus_id :: int8? from papers
        where enriched_at is not null
          and coalesce(refreshed_at, enriched_at) < now() - interval '1 day'
          and id > $1 :: int8
        order by id limit $2 :: int4
      |]
  pure [(paperId, paperIds arxivId aclId corpusId) | (paperId, arxivId, aclId, corpusId) <- toList rows]

-- Papers S2 no longer returns keep their values but still count as refreshed, so
-- they aren't asked for again on every run.
saveCitations :: [(Int64, Maybe Citations)] -> Session ()
saveCitations batch =
  Session.statement
    ( Vector.fromList (map fst batch),
      Vector.fromList (map (fmap (.citationCount) . snd) batch),
      Vector.fromList (map ((>>= (.venue)) . snd) batch),
      Vector.fromList (map (fmap (intArrayLiteral . (.authorHIndexes)) . snd) batch)
    )
    [resultlessStatement|
      update papers
      set s2_citation_count = coalesce(batch.citation_count, papers.s2_citation_count),
          venue = coalesce(papers.venue, batch.venue),
          s2_venue = coalesce(batch.venue, papers.s2_venue),
          s2_author_h_indexes = coalesce(batch.author_h_indexes :: int4[], papers.s2_author_h_indexes),
          refreshed_at = now()
      from unnest($1 :: int8[], $2 :: int4?[], $3 :: text?[], $4 :: text?[])
        as batch (id, citation_count, venue, author_h_indexes)
      where papers.id = batch.id
    |]

-- What a list searches for: papers whose title and abstract have the words, papers by how
-- close their vectors of a model are to a query's, or papers whose PDF in the user's library
-- has the words.
data Search = NoSearch | WordSearch Text | VectorSearch Text [Float] | FileSearch Text

-- Signals are loaded for every paper: scores are scaled against the whole collection,
-- and filtering, sorting and paging happen in Haskell; details are fetched for the
-- visible page only. They come as one row of arrays, since libpq is read through a
-- foreign call per cell, which for over a hundred thousand rows cost seconds. The search
-- query is materialized once, because in a prepared statement it was otherwise parsed
-- again for every paper, and its matches are found through the search index rather than
-- by reading every paper's search vector. Topic fits are read from topic_fits, and only
-- with a topic, since decoding a hundred thousand empty ones took a while too. Papers only someone's import knows are
-- shown to those who have them in their library.
signals :: UserId -> Maybe Int64 -> Search -> Session [Signals]
signals (UserId userId) topicId search = do
  (ids, published, cited, reputations, positives, negatives, tiers, venueKeys, textRanks) <-
    Session.statement
      (userId, titleWords, topicId, Vector.fromList <$> vector, model, fileWords)
      [singletonStatement|
        with terms as materialized (select paper_search_query($2 :: text?) as query),
        file_terms as materialized (select paper_search_query($6 :: text?) as query),
        matches as (
          select p.id, ts_rank_cd(p.search, terms.query) as rank
          from papers p, terms where p.search @@ terms.query
          union all
          select e.paper_id, (1 - (e.embedding <=> cast($4 :: float4[]? as vector))) :: float4
          from paper_embeddings e
          where $4 :: float4[]? is not null and e.model = $5 :: text?
          union all
          select f.paper_id, max(ts_rank_cd(t.search, file_terms.query))
          from paper_files f join file_texts t on t.sha256 = f.sha256, file_terms
          where f.user_id = $1 :: int8 and not f.deleted and t.search @@ file_terms.query
          group by f.paper_id
        ),
        listed as (
          select p.id, p.published_on, p.citation_count, p.author_reputation, f.positive, f.negative,
                 vt.tier, p.venue_key,
                 matches.rank as text_rank
          from papers p
          left join matches on matches.id = p.id
          left join topic_fits f on f.paper_id = p.id
            and f.topic_id = (select id from topics where id = $3 :: int8? and user_id = $1 :: int8)
          left join venue_tiers vt on vt.venue = p.venue_key
          where not p.imported or exists (select from library_entries le where le.user_id = $1 :: int8 and le.paper_id = p.id)
        )
        select coalesce(array_agg(id), '{}') :: int8[], coalesce(array_agg(published_on), '{}') :: date[],
               coalesce(array_agg(citation_count), '{}') :: int4?[], coalesce(array_agg(author_reputation), '{}') :: float8?[],
               case when $3 :: int8? is null then '{}' else coalesce(array_agg(positive), '{}') end :: float8?[],
               case when $3 :: int8? is null then '{}' else coalesce(array_agg(negative), '{}') end :: float8?[],
               coalesce(array_agg(tier), '{}') :: text?[],
               coalesce(array_agg(venue_key), '{}') :: text?[], coalesce(array_agg(text_rank), '{}') :: float4?[]
        from listed
      |]
  entryOf <- libraryEntries userId
  verdictOf <- maybe (pure Map.empty) (topicVerdicts userId) topicId
  let at = (Vector.!)
  pure
    [ Signals
        { paperId,
          publishedOn = published `at` i,
          citationCount = cited `at` i,
          authorReputation = reputations `at` i,
          similarity = (\positive -> Similarity {positive, negative = join (negatives Vector.!? i)}) <$> join (positives Vector.!? i),
          verdict = Map.lookup paperId verdictOf,
          entry = Map.lookup paperId entryOf,
          tier = tiers `at` i >>= parseTier,
          venueKey = venueKeys `at` i,
          textRank = realToFrac <$> textRanks `at` i
        }
    | (i, paperId) <- zip [0 ..] (Vector.toList ids)
    ]
  where
    (titleWords, vector, model, fileWords) = case search of
      NoSearch -> (Nothing, Nothing, Nothing, Nothing)
      WordSearch t -> (Just t, Nothing, Nothing, Nothing)
      VectorSearch m v -> (Nothing, Just v, Just m, Nothing)
      FileSearch t -> (Nothing, Nothing, Nothing, Just t)

topicVerdicts :: Int64 -> Int64 -> Session (Map.Map Int64 Polarity)
topicVerdicts userId topicId = do
  verdicts <-
    Session.statement
      (userId, topicId)
      [vectorStatement|
        select s.paper_id :: int8, s.polarity :: text
        from topic_seeds s join topics t on t.id = s.topic_id
        where s.topic_id = $2 :: int8 and t.user_id = $1 :: int8
      |]
  pure (Map.fromList [(paperId, polarity) | (paperId, raw) <- toList verdicts, Just polarity <- [parsePolarity raw]])

-- The papers of a library without the rest of the collection, so without a topic or a search.
librarySignals :: UserId -> Session [Signals]
librarySignals (UserId userId) = do
  entryOf <- libraryEntries userId
  rows <-
    Session.statement
      userId
      [vectorStatement|
        select p.id :: int8, p.published_on :: date, p.citation_count :: int4?, p.author_reputation :: float8?,
               vt.tier :: text?, p.venue_key :: text?
        from library_entries le
        join papers p on p.id = le.paper_id
        left join venue_tiers vt on vt.venue = p.venue_key
        where le.user_id = $1 :: int8
      |]
  pure
    [ Signals
        { paperId,
          publishedOn,
          citationCount,
          authorReputation,
          similarity = Nothing,
          verdict = Nothing,
          entry = Map.lookup paperId entryOf,
          tier = tier >>= parseTier,
          venueKey,
          textRank = Nothing
        }
    | (paperId, publishedOn, citationCount, authorReputation, tier, venueKey) <- toList rows
    ]

-- The highest citation rate and the best author reputation among the papers the user's lists
-- show, which the scores of a library without a topic or a search are scaled by. No paper's rate
-- exceeds its count, so once the most cited papers give a rate, only papers cited at least that
-- often can beat it, and those few are read from the index.
collectionScale :: UserId -> Day -> Session Scale
collectionScale (UserId userId) today = do
  mostCited <-
    Session.statement
      ()
      [vectorStatement|
        select citation_count :: int4, published_on :: date from papers
        where not imported and citation_count is not null order by citation_count desc limit 100
      |]
  let rateOf (cited, day) = citationRate today day (fromIntegral cited)
      bound = maximum (0 : map rateOf (toList mostCited))
  candidates <-
    Session.statement
      (userId, floor bound)
      [vectorStatement|
        select citation_count :: int4, published_on :: date from papers where not imported and citation_count >= $2 :: int4
        union all
        select p.citation_count :: int4, p.published_on :: date
        from library_entries le join papers p on p.id = le.paper_id
        where le.user_id = $1 :: int8 and p.imported and p.citation_count >= $2 :: int4
      |]
  bestReputation <-
    Session.statement
      userId
      [singletonStatement|
        select greatest(0, (select max(author_reputation) from papers where not imported),
                        (select max(p.author_reputation) from library_entries le join papers p on p.id = le.paper_id where le.user_id = $1 :: int8)) :: float8
      |]
  pure Scale {lowestFit = 1, highestFit = 0, highestRate = maximum (bound : map rateOf (toList candidates)), bestReputation, bestRank = 0}

libraryEntries :: Int64 -> Session (Map.Map Int64 Entry)
libraryEntries userId = do
  rows <-
    Session.statement
      userId
      [vectorStatement|
        select le.paper_id :: int8, le.status :: text?, le.starred :: bool,
               coalesce((select array_agg(eg.group_id) from entry_groups eg where eg.user_id = le.user_id and eg.paper_id = le.paper_id), '{}') :: int8[],
               exists (select from paper_files pf where pf.user_id = le.user_id and pf.paper_id = le.paper_id and pf.kind = 'pdf' and not pf.deleted) :: bool
        from library_entries le where le.user_id = $1 :: int8
      |]
  pure (Map.fromList [(paperId, Entry {status = status >>= parseStatus, starred, groups = Set.fromList (Vector.toList groups), hasPdf}) | (paperId, status, starred, groups, hasPdf) <- toList rows])

papersByIds :: [Int64] -> Session [StoredPaper]
papersByIds ids = do
  rows <-
    Session.statement
      (Vector.fromList ids)
      [vectorStatement|
        select p.id :: int8, p.arxiv_id :: text?, p.acl_id :: text?, p.s2_corpus_id :: int8?,
               p.title :: text, p.abstract :: text, p.authors :: text[],
               p.comment :: text?, p.venue :: text?, p.citation_count :: int4?, p.published_on :: date,
               p.date_precision :: text, coalesce(p.author_h_indexes, '{}') :: int4?[]
        from papers p where p.id = any ($1 :: int8[])
      |]
  pure (map storedPaper (toList rows))

-- By the cosine similarity of their vectors, among those of the paper's model and those the
-- user may see, as in `visiblePapers`.
nearestPapers :: UserId -> Int64 -> Int -> Session [(Int64, Double)]
nearestPapers (UserId userId) paperId limit =
  toList
    <$> Session.statement
      (userId, paperId, fromIntegral limit)
      [vectorStatement|
        select other.paper_id :: int8, (1 - (other.embedding <=> e.embedding)) :: float8
        from paper_embeddings e
        join paper_embeddings other on other.model = e.model and other.paper_id <> e.paper_id
        join papers p on p.id = other.paper_id
        where e.paper_id = $2 :: int8
          and (not p.imported or exists (select from library_entries le where le.user_id = $1 :: int8 and le.paper_id = p.id))
        order by other.embedding <=> e.embedding
        limit $3 :: int4
      |]

-- Those of the papers the user may see: a paper only imported from someone's BibTeX is
-- theirs alone while it is in their library.
visiblePapers :: UserId -> [Int64] -> Session [Int64]
visiblePapers (UserId userId) ids =
  toList
    <$> Session.statement
      (userId, Vector.fromList ids)
      [vectorStatement|
        select p.id :: int8 from papers p
        where p.id = any ($2 :: int8[])
          and (not p.imported or exists (select from library_entries le where le.user_id = $1 :: int8 and le.paper_id = p.id))
      |]

storedPaper :: (Int64, Maybe Text, Maybe Text, Maybe Int64, Text, Text, Vector Text, Maybe Text, Maybe Text, Maybe Int32, Day, Text, Vector (Maybe Int32)) -> StoredPaper
storedPaper (paperId, arxivId, aclId, corpusId, title, abstract, authors, comment, venue, citationCount, publishedOn, precision, hIndexes) =
  StoredPaper
    { paperId,
      ids = paperIds arxivId aclId corpusId,
      title,
      abstract,
      authors = toList authors,
      comment,
      venue,
      citationCount,
      publishedOn,
      datePrecision = parsePrecision precision,
      authorHIndexes = toList hIndexes
    }

paperIds :: Maybe Text -> Maybe Text -> Maybe Int64 -> PaperIds
paperIds arxivId aclId corpusId = PaperIds {arxivId = arxivId >>= parseArxivId, aclId = aclId >>= parseAclId, corpusId}

intArrayLiteral :: [Maybe Int32] -> Text
intArrayLiteral values = "{" <> Text.intercalate "," (map (maybe "NULL" (Text.pack . show)) values) <> "}"

vectorLiteral :: [Float] -> Text
vectorLiteral values = "[" <> Text.intercalate "," (map (Text.pack . show) values) <> "]"

-- What Citadel and the user know of each paper to cite it.
citedPapers :: UserId -> [Int64] -> Session [(Int64, CitedPaper)]
citedPapers (UserId userId) ids = do
  rows <-
    Session.statement
      (userId, Vector.fromList ids)
      [vectorStatement|
        select p.id :: int8, i.bibtex :: text?, p.acl_id :: text?, p.acl_bibtex :: text?, p.arxiv_id :: text?, p.title :: text, p.authors :: text[],
               extract(year from p.published_on) :: int8, p.venue :: text?, p.doi :: text?
        from papers p left join imported_entries i on i.user_id = $1 :: int8 and i.paper_id = p.id
        where p.id = any ($2 :: int8[])
      |]
  pure
    [ (paperId, CitedPaper {importedBibtex, aclId, aclBibtex, arxivId, title, authors = Vector.toList authors, year = fromIntegral year, venue, doi})
    | (paperId, importedBibtex, aclId, aclBibtex, arxivId, title, authors, year, venue, doi) <- toList rows
    ]
