{-# LANGUAGE QuasiQuotes #-}

module Citadel.Db.Papers
  ( countPapers,
    missingArxivIds,
    insertPaper,
    unenrichedArxivIds,
    saveEnrichment,
  )
where

import Citadel.Domain.ArxivId (ArxivId, arxivIdText)
import Citadel.Domain.Paper (ArxivPaper (..), Enrichment (..))
import Data.Int (Int32, Int64)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (Day)
import Data.Vector (Vector)
import Data.Vector qualified as Vector
import Hasql.Session (Session)
import Hasql.Session qualified as Session
import Hasql.TH (resultlessStatement, singletonStatement, vectorStatement)

countPapers :: Session Int64
countPapers =
  Session.statement () [singletonStatement| select count(*) :: int8 from papers |]

missingArxivIds :: [ArxivId] -> Session (Vector Text)
missingArxivIds ids =
  Session.statement
    (Vector.fromList (map arxivIdText ids))
    [vectorStatement|
      select candidate.id :: text
      from unnest($1 :: text[]) as candidate (id)
      where not exists (select 1 from papers where papers.arxiv_id = candidate.id)
    |]

insertPaper :: Day -> ArxivPaper -> Session ()
insertPaper announcedOn paper =
  Session.statement
    ( arxivIdText paper.arxivId,
      paper.title,
      paper.abstract,
      Vector.fromList paper.authors,
      paper.comment,
      paper.publishedOn,
      announcedOn
    )
    [resultlessStatement|
      insert into papers (arxiv_id, title, abstract, authors, comment, published_on, announced_on)
      values ($1 :: text, $2 :: text, $3 :: text, $4 :: text[], $5 :: text?, $6 :: date, $7 :: date)
      on conflict (arxiv_id) do nothing
    |]

unenrichedArxivIds :: Int32 -> Session (Vector Text)
unenrichedArxivIds limit =
  Session.statement
    limit
    [vectorStatement|
      select arxiv_id :: text from papers where enriched_at is null order by id limit $1 :: int4
    |]

saveEnrichment :: ArxivId -> Enrichment -> Session ()
saveEnrichment arxivId enrichment =
  Session.statement
    ( arxivIdText arxivId,
      enrichment.corpusId,
      enrichment.tldr,
      enrichment.venue,
      enrichment.citationCount,
      vectorLiteral <$> enrichment.embedding
    )
    [resultlessStatement|
      update papers
      set s2_corpus_id = $2 :: int8,
          tldr = $3 :: text?,
          venue = $4 :: text?,
          citation_count = $5 :: int4,
          embedding = ($6 :: text?) :: vector,
          enriched_at = now()
      where arxiv_id = $1 :: text
    |]

vectorLiteral :: [Float] -> Text
vectorLiteral values = "[" <> Text.intercalate "," (map (Text.pack . show) values) <> "]"
