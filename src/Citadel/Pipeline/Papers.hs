module Citadel.Pipeline.Papers (listPapers, selectedPapers, libraryPapers) where

import Citadel.App (App)
import Citadel.Db (runDb)
import Citadel.Db.Library qualified as Library
import Citadel.Db.Papers qualified as Papers
import Citadel.Db.Weights qualified as Weights
import Citadel.Domain.Library (Shelf (..))
import Citadel.Domain.Paper (StoredPaper (..))
import Citadel.Domain.Scoring (Direction (..), ListQuery (..), Scored (..), Signals (..), SortBy (..), pageSize, score, selectionFor, selects, sortScored)
import Citadel.Domain.User (UserId)
import Citadel.Telemetry (traced)
import Control.Monad.Reader (liftIO)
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
  let visible = take pageSize (drop ((q.page - 1) * pageSize) (sortScored q.sortBy q.direction selected))
  details <- runDb (Papers.papersByIds (map (.signals.paperId) visible))
  let byId = Map.fromList [(p.paperId, p) | p <- details]
  pure (length selected, [(s, p) | s <- visible, Just p <- [Map.lookup s.signals.paperId byId]])

-- All papers a list shows, in its order, without paging.
selectedPapers :: UserId -> Maybe Shelf -> ListQuery -> App [Int64]
selectedPapers user shelf q = traced "selected_papers" $ map (.signals.paperId) . sortScored q.sortBy q.direction <$> selection user shelf q

-- The user's library or those of the given papers still in it, scored as they would be listed.
libraryPapers :: UserId -> Maybe (Set Int64) -> App [(Scored, StoredPaper)]
libraryPapers user wanted = traced "library_papers" $ do
  scored <- selection user (Just Shelf {wanted = Nothing, starredOnly = False}) everything
  let chosen = [s | s <- scored, maybe True (Set.member s.signals.paperId) wanted]
  details <- runDb (Papers.papersByIds (map (.signals.paperId) chosen))
  let byId = Map.fromList [(p.paperId, p) | p <- details]
  pure [(s, p) | s <- chosen, Just p <- [Map.lookup s.signals.paperId byId]]
  where
    everything =
      ListQuery
        { search = Nothing,
          days = Nothing,
          from = Nothing,
          to = Nothing,
          topicId = Nothing,
          minRelevance = Nothing,
          venue = Nothing,
          group = Nothing,
          sortBy = ByTotal,
          direction = Descending,
          page = 1
        }

selection :: UserId -> Maybe Shelf -> ListQuery -> App [Scored]
selection user shelf q = do
  today <- utctDay <$> liftIO getCurrentTime
  weights <- runDb (Weights.loadWeights user)
  everything <- runDb (Papers.signals user q.topicId q.search)
  groups <- maybe (pure []) (const (runDb (Library.listGroups user))) q.group
  pure (filter (selects (selectionFor today shelf groups q)) (score today weights (isJust q.topicId) everything))
