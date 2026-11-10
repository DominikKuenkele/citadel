module Citadel.Pipeline.Papers (listPapers, selectedPapers, libraryPapers, similarPapers, paperDetails) where

import Citadel.App (App, Env (..))
import Citadel.Db (runDb)
import Citadel.Db.Library qualified as Library
import Citadel.Db.Papers qualified as Papers
import Citadel.Db.Weights qualified as Weights
import Citadel.Domain.Library (Shelf (..))
import Citadel.Domain.Paper (StoredPaper (..))
import Citadel.Domain.Scoring (ListQuery (..), Matching (..), Scored (..), Signals (..), closest, pageSize, scaleOf, score, selectionFor, selects, sortScored)
import Citadel.Domain.User (UserId)
import Citadel.Sources.Embedder qualified as Embedder
import Citadel.Telemetry (traced)
import Control.Exception (evaluate)
import Control.Monad.Reader (asks, liftIO)
import Data.Functor (($>), (<&>))
import Data.Int (Int64)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Time (getCurrentTime, utctDay)

-- Every paper is scored, since topic fit, citations and reputation are scaled relative
-- to the whole collection; only the requested page is sorted and loaded in full.
listPapers :: UserId -> Maybe Shelf -> ListQuery -> App (Int, [(Scored, StoredPaper)])
listPapers user shelf q = traced "list_papers" $ do
  selected <- selection user shelf q
  -- The lazy merge sort only orders as far as the requested page needs.
  visible <- traced "sort_papers" (forced (take pageSize (drop ((q.page - 1) * pageSize) (sortScored q.sortBy q.direction selected))))
  details <- runDb (Papers.papersByIds (map (.signals.paperId) visible))
  let byId = Map.fromList [(p.paperId, p) | p <- details]
  pure (length selected, [(s, p) | s <- visible, Just p <- [Map.lookup s.signals.paperId byId]])

-- All papers a list shows, in its order, without paging.
selectedPapers :: UserId -> Maybe Shelf -> ListQuery -> App [Int64]
selectedPapers user shelf q = traced "selected_papers" $ do
  selected <- selection user shelf q
  traced "sort_papers" (forced (sortScored q.sortBy q.direction selected)) <&> map (.signals.paperId)

-- The user's library or those of the given papers still in it, scored as they would be
-- listed: without a topic or a search, only the collection's maxima scale them.
libraryPapers :: UserId -> Maybe (Set Int64) -> App [(Scored, StoredPaper)]
libraryPapers user wanted = traced "library_papers" $ do
  today <- utctDay <$> liftIO getCurrentTime
  weights <- runDb (Weights.loadWeights user)
  scale <- runDb (Papers.collectionScale user today)
  library <- runDb (Papers.librarySignals user)
  let chosen = [s | s <- score today weights False scale library, maybe True (Set.member s.signals.paperId) wanted]
  details <- runDb (Papers.papersByIds (map (.signals.paperId) chosen))
  let byId = Map.fromList [(p.paperId, p) | p <- details]
  pure [(s, p) | s <- chosen, Just p <- [Map.lookup s.signals.paperId byId]]

-- The papers closest to one by their vectors, closest first, with their cosine similarity.
similarPapers :: UserId -> Int64 -> Int -> App [(Double, StoredPaper)]
similarPapers user paperId limit = traced "similar_papers" $ do
  seen <- runDb (Papers.visiblePapers user [paperId])
  nearest <- if null seen then pure [] else runDb (Papers.nearestPapers user paperId limit)
  details <- runDb (Papers.papersByIds (map fst nearest))
  let byId = Map.fromList [(p.paperId, p) | p <- details]
  pure [(similarity, p) | (i, similarity) <- nearest, Just p <- [Map.lookup i byId]]

-- Those of the papers the user may see, in the given order.
paperDetails :: UserId -> [Int64] -> App [StoredPaper]
paperDetails user ids = traced "paper_details" $ do
  details <- runDb (Papers.papersByIds =<< Papers.visiblePapers user ids)
  let byId = Map.fromList [(p.paperId, p) | p <- details]
  pure [p | i <- ids, Just p <- [Map.lookup i byId]]

selection :: UserId -> Maybe Shelf -> ListQuery -> App [Scored]
selection user shelf q = do
  today <- utctDay <$> liftIO getCurrentTime
  weights <- runDb (Weights.loadWeights user)
  search <- case q.search of
    Nothing -> pure Papers.NoSearch
    Just text -> case q.matching of
      MatchWords -> pure (Papers.WordSearch text)
      MatchFullText -> pure (Papers.FileSearch text)
      MatchMeaning -> do
        embedder <- asks envEmbedder
        uncurry Papers.VectorSearch <$> liftIO (Embedder.embedQuery embedder text)
  everything <- traced "load_signals" (runDb (Papers.signals user q.topicId search))
  groups <- maybe (pure []) (const (runDb (Library.listGroups user))) q.group
  let byMeaning = if isJust q.search && q.matching == MatchMeaning then closest else id
  traced "score_papers" (forced (byMeaning (filter (selects (selectionFor today shelf groups q)) (score today weights (isJust q.topicId) (scaleOf today everything) everything))))

-- Evaluated within the span that names the work; lazily, it would run inside whatever
-- needs the result first, like the encoding of the next query's parameters.
forced :: [Scored] -> App [Scored]
forced scored = liftIO (evaluate (foldr (\s rest -> s.total `seq` rest) () scored)) $> scored
