module Citadel.E2E.IngestSpec (spec) where

import Citadel.App (Env (..), runApp)
import Citadel.E2E.Harness
import Citadel.E2E.Upstream (OAWork (..), S2Paper (..), Upstream (..))
import Citadel.Pipeline.Ingest (runStepsOnce)
import Data.IORef (atomicModifyIORef', readIORef, writeIORef)
import Data.Text (Text)
import Test.Hspec

spec :: Spec
spec = around withCitadel $ describe "the hourly run" $ do
  it "imports all sources, enriches papers despite S2 refusing at first and leaving one out, and merges the Anthology version into the preprint" $ \c -> do
    prepare c
    writeIORef c.upstream.s2Refusals 2
    exec c "insert into papers (doi, title, abstract, authors, published_on, imported) values ('10.1016/j.cogsci.2020.1', 'Journal Article', '', '{}', '2020-01-01', true)"
    atomicModifyIORef' c.upstream.s2Papers (\ps -> (ps <> [S2Paper {corpusId = 1006, arxivId = Nothing, aclId = Nothing, doi = Just "10.1016/J.COGSCI.2020.1", citationCount = 8, venue = "Cognitive Science", hIndexes = [4]}], ()))
    runApp' c runStepsOnce

    let paper arxivId column = queryText c ("select " <> column <> "::text from papers where arxiv_id = " <> lit arxivId)
    -- Imported: four arXiv records, the five Anthology papers (one merged away), the venue's three papers and the library's one.
    queryText c "select count(*)::text from papers" `shouldReturn` "12"
    queryText c "select count(*)::text from papers where s2_venue = 'Interspeech'" `shouldReturn` "3"

    -- cmp-lg/9710001 comes first in the batch and gets no answer; the papers after it
    -- still get their own data instead of their neighbour's.
    paper "cmp-lg/9710001" "enriched_at" `shouldReturn` ""
    paper "2601.08892" "s2_corpus_id || ' ' || citation_count" `shouldReturn` "1002 7"
    paper "2610.37068" "s2_corpus_id || ' ' || citation_count" `shouldReturn` "1001 5"
    queryText c "select s2_corpus_id::text from papers where acl_id = '2026.wslp-1.1'" `shouldReturn` "1003"
    queryText c "select count(*)::text from papers where acl_id = '2024.stil-1.1' and enriched_at is null" `shouldReturn` "1"
    -- S2 doesn't know it by its Anthology id, but by its DOI.
    queryText c "select s2_corpus_id::text from papers where acl_id = '2026.surgellm-1.17'" `shouldReturn` "1005"
    queryText c "select s2_corpus_id::text from papers where title = 'Journal Article'" `shouldReturn` "1006"

    queryText c "select count(*)::text from papers where acl_id = '2026.trustnlp-main.4'" `shouldReturn` "1"
    paper "2610.37068" "acl_id || ' | ' || venue || ' | ' || venue_key" `shouldReturn` "2026.trustnlp-main.4 | Proceedings of the 6th Workshop on Trustworthy NLP (TrustNLP 2026) | trustnlp"
    paper "2610.37068" "split_part(acl_bibtex, chr(10), 1)" `shouldReturn` "@inproceedings{chen-etal-2026-uncertainty-aware-proxy,"

    queryText c "select string_agg(stage || '=' || coalesce(error, 'ok'), ' ' order by stage) from pipeline_runs"
      `shouldReturn` "annotations=ok anthology=ok arxiv=ok citations=ok embeddings=ok enrichment=ok file-cleanup=ok openalex=ok texts=ok venue-aliases=ok venues=ok"
    queryText c "select count(*) || ' ' || string_agg(distinct model, ',') from paper_embeddings" `shouldReturn` "12 fake-embedder"

  it "skips an unchanged Anthology, and asks again about pending papers only a day later and about citations a week later" $ \c -> do
    prepare c
    runApp' c runStepsOnce
    writeIORef c.upstream.s2LeftOut []
    atomicModifyIORef' c.upstream.s2Papers (\ps -> ([p {citationCount = if p.corpusId == 1001 then 42 else p.citationCount} | p <- ps], ()))

    runApp' c runStepsOnce
    queryText c "select (enriched_at is not null)::text from papers where arxiv_id = 'cmp-lg/9710001'" `shouldReturn` "false"
    queryText c "select citation_count::text from papers where arxiv_id = '2610.37068'" `shouldReturn` "5"

    exec c "update source_states set checked_at = now() - interval '2 days'; update papers set enriched_at = now() - interval '9 days' where enriched_at is not null; update papers set looked_up_at = now() - interval '2 days'"
    runApp' c runStepsOnce

    readIORef c.upstream.anthologyDownloads `shouldReturn` 1
    queryText c "select count(*)::text from papers" `shouldReturn` "11"
    queryText c "select (enriched_at is not null)::text from papers where arxiv_id = 'cmp-lg/9710001'" `shouldReturn` "true"
    queryText c "select citation_count::text from papers where arxiv_id = '2610.37068'" `shouldReturn` "42"

  it "runs every step even when one fails, and records which failed" $ \c -> do
    prepare c
    writeIORef c.upstream.s2Down True
    runApp' c runStepsOnce
    queryText c "select string_agg(stage, ' ' order by stage) from pipeline_runs where error is null" `shouldReturn` "annotations anthology arxiv citations embeddings file-cleanup openalex texts venue-aliases"
    queryText c "select error from pipeline_runs where stage = 'venues'" `shouldReturn` "HttpStatusError 403 \"{\\\"message\\\":\\\"Forbidden\\\"}\""
    queryText c "select error from pipeline_runs where stage = 'enrichment'" `shouldReturn` "HttpStatusError 403 \"{\\\"message\\\":\\\"Forbidden\\\"}\""
    queryText c "select count(*)::text from papers" `shouldReturn` "9"

  it "keeps papers pending when S2 knows none of a batch, instead of failing the stage" $ \c -> do
    prepare c
    writeIORef c.upstream.s2Papers []
    runApp' c runStepsOnce
    queryText c "select coalesce(error, 'ok') from pipeline_runs where stage = 'enrichment'" `shouldReturn` "ok"
    queryText c "select count(*)::text from papers where enriched_at is null and looked_up_at is not null" `shouldReturn` "12"

  it "embeds papers again whose vector came from another model" $ \c -> do
    prepare c
    runApp' c runStepsOnce
    exec c "update paper_embeddings set model = 'old-model' where paper_id = (select id from papers where arxiv_id = '2601.08892')"
    runApp' c runStepsOnce
    queryText c "select string_agg(distinct model, ',') from paper_embeddings" `shouldReturn` "fake-embedder"

  it "merges an Anthology paper into its arXiv version when only OpenAlex files them as one work" $ \c -> do
    preparedWithOpenAlex c
    runApp' c runStepsOnce
    queryText c "select count(*) || ' ' || bool_and(arxiv_id = '2610.37068')::text from papers where acl_id = '2026.trustnlp-main.4'" `shouldReturn` "1 true"
    queryText c "select oa_work_id || ' ' || doi from papers where arxiv_id = '2610.37068'" `shouldReturn` "W1 10.18653/v1/2026.trustnlp-main.4"

  it "ranks with the higher citation count and the higher h-index per author of both sources" $ \c -> do
    preparedWithOpenAlex c
    runApp' c runStepsOnce
    queryText c "select s2_citation_count || ' ' || oa_citation_count || ' ' || citation_count from papers where arxiv_id = '2610.37068'" `shouldReturn` "5 9 9"
    queryText c "select author_h_indexes::text || ' ' || round(author_reputation::numeric, 2) from papers where arxiv_id = '2610.37068'" `shouldReturn` "{10,20} 14.44"

  it "imports at most the import limit from each source" $ \c -> do
    prepare c
    runApp c.env {envImportLimit = Just 2} runStepsOnce
    queryText c "select string_agg(ref, ' ' order by ref) from (select coalesce(arxiv_id, acl_id, s2_corpus_id::text) as ref from papers) as refs"
      `shouldReturn` "2026.dnd-17.1 2026.wslp-1.1 2505.19437 2610.37068 281387130 cmp-lg/9710001"

  it "updates stored papers from re-harvested records and a changed Anthology dump" $ \c -> do
    prepare c
    runApp' c runStepsOnce
    -- Stored with a later version's date, as arXiv's other format reported it.
    exec c "update papers set title = 'Old title', comment = null, published_on = '2009-11-30' where arxiv_id = 'cmp-lg/9710001'; update papers set title = 'Old title' where acl_id = '2024.stil-1.1'; update papers set venue = 'Old venue' where acl_id = '2026.trustnlp-main.4'; update source_states set etag = null, checked_at = now() - interval '2 days'"
    runApp' c runStepsOnce
    queryText c "select title || ' | ' || comment from papers where arxiv_id = 'cmp-lg/9710001'" `shouldReturn` "Use of Weighted Finite State Transducers in Part of Speech Tagging | uses psfig, ipamacs"
    queryText c "select published_on::text from papers where arxiv_id = 'cmp-lg/9710001'" `shouldReturn` "1997-10-10"
    queryText c "select left(title, 18) from papers where acl_id = '2024.stil-1.1'" `shouldReturn` "A Linguagem em Foc"
    queryText c "select title || ' | ' || venue from papers where acl_id = '2026.trustnlp-main.4'" `shouldReturn` "Hierarchical Low-Rank Reparameterization for Parameter-Efficient Fine-Tuning | Proceedings of the 6th Workshop on Trustworthy NLP (TrustNLP 2026)"
    queryText c "select count(*)::text from papers" `shouldReturn` "11"

  it "carries the seeds and library marks of a merged paper over to the paper it merges into" $ \c -> do
    prepare c
    writeIORef c.upstream.s2Papers (knownPapers False)
    runApp' c runStepsOnce
    anthologyPaper <- queryText c "select id::text from papers where acl_id = '2026.trustnlp-main.4' and arxiv_id is null"
    let lookedUpAt = queryText c ("select looked_up_at::text from papers where id = " <> anthologyPaper)
    beforeSeeding <- lookedUpAt
    topicId <- newTopic c alice "Topic"
    _ <- addSeed c alice topicId "2026.trustnlp-main.4"
    _ <- sendJson c alice "PUT" ("/api/papers/" <> anthologyPaper <> "/status") "{\"status\":\"toRead\"}"
    _ <- sendJson c alice "PUT" ("/api/papers/" <> anthologyPaper <> "/star") "{\"starred\":true}"
    -- The seed's own lookup must be over before S2 learns the link, or it marks the paper
    -- looked up after the reset below and the run skips it.
    eventually ((beforeSeeding /=) <$> lookedUpAt)

    writeIORef c.upstream.s2Papers (knownPapers True)
    exec c "update papers set looked_up_at = now() - interval '2 days'"
    runApp' c runStepsOnce

    queryText c "select count(*)::text from papers where acl_id = '2026.trustnlp-main.4'" `shouldReturn` "1"
    let markedPaper table = queryText c ("select string_agg(p.arxiv_id, ',') from " <> table <> " m join papers p on p.id = m.paper_id")
    markedPaper "topic_seeds" `shouldReturn` "2610.37068"
    queryText c "select p.arxiv_id || ' ' || e.status || ' ' || e.starred from library_entries e join papers p on p.id = e.paper_id"
      `shouldReturn` "2610.37068 to-read true"
  where
    alice = Just "alice"

-- S2 doesn't know the TrustNLP paper as the Anthology version of 2610.37068, but OpenAlex
-- files both under one work, with other citation and h-index figures.
preparedWithOpenAlex :: Citadel -> IO ()
preparedWithOpenAlex c = do
  prepare c
  writeIORef c.upstream.s2Papers (knownPapers False)
  writeIORef c.upstream.oaWorks [OAWork {oaId = "W1", oaDoi = "10.18653/v1/2026.trustnlp-main.4", oaArxiv = Just "2610.37068", oaAcl = Just "2026.trustnlp-main.4", oaCitations = 9, oaVenue = Just "TrustNLP 2026", oaAuthors = [("A1", 5), ("A2", 20)]}]

prepare :: Citadel -> IO ()
prepare c = do
  exec c "insert into venues (name, query) values ('Interspeech', 'Interspeech')"
  writeIORef c.upstream.s2LeftOut ["ARXIV:cmp-lg/9710001"]
  writeIORef c.upstream.s2Papers (knownPapers True)

knownPapers :: Bool -> [S2Paper]
knownPapers linked =
  [ s2 1001 (Just "2610.37068") (if linked then Just "2026.trustnlp-main.4" else Nothing) 5 "TrustNLP",
    s2 1002 (Just "2601.08892") Nothing 7 "arXiv.org",
    s2 1003 Nothing (Just "2026.wslp-1.1") 2 "WSLP",
    s2 1004 (Just "cmp-lg/9710001") Nothing 30 "arXiv.org",
    s2 278905343 (Just "2505.19437") Nothing 3 "Interspeech",
    (s2 1005 Nothing Nothing 4 "SURGeLLM") {doi = Just "10.18653/V1/2026.surgellm-1.17"}
  ]
  where
    s2 :: Int -> Maybe Text -> Maybe Text -> Int -> Text -> S2Paper
    s2 corpusId arxivId aclId citationCount venue =
      S2Paper {corpusId, arxivId, aclId, doi = Nothing, citationCount, venue, hIndexes = [10, 3]}
