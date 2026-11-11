module Citadel.Pipeline.Papers
  ( listPapers,
    selectedPapers,
    libraryPapers,
    similarPapers,
    paperDetails,
    loadMemory,
    currentCatalog,
  )
where

import Citadel.App (App, Cache (..), Env (..), runApp)
import Citadel.Db (runDb)
import Citadel.Db.Catalog qualified as Catalog
import Citadel.Db.Library qualified as Library
import Citadel.Db.Papers qualified as Papers
import Citadel.Db.TopicFits qualified as TopicFits
import Citadel.Db.VenueTiers qualified as VenueTiers
import Citadel.Db.Weights qualified as Weights
import Citadel.Domain.Catalog (Catalog, CatalogPaper (..), CollectionScale (..))
import Citadel.Domain.Catalog qualified as Catalog
import Citadel.Domain.Fits (Fits)
import Citadel.Domain.Fits qualified as Fits
import Citadel.Domain.Library (Entry, Shelf (..))
import Citadel.Domain.Paper (StoredPaper (..))
import Citadel.Domain.Scoring (ListQuery (..), Matching (..), Scale (..), Scored (..), Signals (..), Similarity (..), Weights, citationRate, fitRange, pageSize, score, selectionFor, selects, sortScored)
import Citadel.Domain.TextMatch (matchScore, queryWords)
import Citadel.Domain.Topic (Polarity)
import Citadel.Domain.User (UserId (..))
import Citadel.Domain.Vectors (Vectors)
import Citadel.Domain.Vectors qualified as Vectors
import Citadel.Domain.Venue (Tier)
import Citadel.Sources.Embedder qualified as Embedder
import Citadel.Telemetry (logInfo, traced)
import Control.Concurrent.MVar (MVar, modifyMVar, modifyMVar_)
import Control.Exception (evaluate)
import Control.Monad.Reader (ask, asks, liftIO)
import Data.Functor (($>), (<&>))
import Data.Int (Int64)
import Data.IntSet qualified as IntSet
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust)
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (Day, UTCTime, diffUTCTime, getCurrentTime, utctDay)
import Data.Vector.Unboxed qualified as Unboxed
import Hasql.Session (Session)
import UnliftIO.Async (concurrently_)

-- How many papers a search by meaning finds: the closest to the query among those the
-- list's other filters let through, so a narrow list, like a library, still finds its own.
meaningHits :: Int
meaningHits = 200

listPapers :: UserId -> Maybe Shelf -> ListQuery -> App (Int, [(Scored, StoredPaper)])
listPapers user shelf q = traced "list_papers" $ do
  selected <- selection user shelf q
  -- The lazy merge sort only orders as far as the requested page needs.
  visible <- traced "sort_papers" (forced (take pageSize (drop ((q.page - 1) * pageSize) (sortScored q.sortBy q.direction selected))))
  withDetails visible <&> \rows -> (length selected, rows)

selectedPapers :: UserId -> Maybe Shelf -> ListQuery -> App [Int64]
selectedPapers user shelf q = traced "selected_papers" $ do
  selected <- selection user shelf q
  traced "sort_papers" (forced (sortScored q.sortBy q.direction selected)) <&> map (.signals.paperId)

libraryPapers :: UserId -> Maybe (Set Int64) -> App [(Scored, StoredPaper)]
libraryPapers user wanted = traced "library_papers" $ do
  today <- utctDay <$> liftIO getCurrentTime
  catalog <- currentCatalog
  view <- userView user
  let library = [s | (_, s) <- listed catalog view Nothing Map.empty, isJust s.entry, maybe True (Set.member s.paperId) wanted]
  withDetails (score today view.weights False (scaleFor today catalog Nothing) library)

similarPapers :: UserId -> Int64 -> Int -> App [(Double, StoredPaper)]
similarPapers user paperId limit = traced "similar_papers" $ do
  catalog <- currentCatalog
  vectors <- currentVectors
  entries <- runDb (Papers.libraryEntries (userKey user))
  let visible i = maybe False (\p -> not p.imported || Map.member i entries) (Catalog.lookup i catalog)
      nearest = case Vectors.vectorOf paperId vectors of
        Just (model, vector) | visible paperId -> Vectors.nearest limit (\i -> i /= paperId && visible i) model vector vectors
        _ -> []
  details <- runDb (Papers.papersByIds (map fst nearest))
  let byId = Map.fromList [(p.paperId, p) | p <- details]
  pure [(similarity, p) | (i, similarity) <- nearest, Just p <- [Map.lookup i byId]]

paperDetails :: UserId -> [Int64] -> App [StoredPaper]
paperDetails user ids = traced "paper_details" $ do
  details <- runDb (Papers.papersByIds =<< Papers.visiblePapers user ids)
  let byId = Map.fromList [(p.paperId, p) | p <- details]
  pure [p | i <- ids, Just p <- [Map.lookup i byId]]

loadMemory :: App ()
loadMemory = concurrently_ (timed "catalog" Catalog.size currentCatalog) (timed "vectors" Vectors.size currentVectors)
  where
    timed :: Text -> (a -> Int) -> App a -> App ()
    timed what count load = do
      started <- liftIO getCurrentTime
      loaded <- load
      finished <- liftIO getCurrentTime
      logInfo ("Loaded the " <> what <> " into memory: " <> Text.pack (show (count loaded)) <> " papers in " <> Text.pack (show (diffUTCTime finished started)))

data UserView = UserView
  { weights :: Weights,
    entries :: Map Int64 Entry,
    tiers :: Map Text Tier
  }

userView :: UserId -> App UserView
userView user = runDb (UserView <$> Weights.loadWeights user <*> Papers.libraryEntries (userKey user) <*> VenueTiers.ratedVenues)

selection :: UserId -> Maybe Shelf -> ListQuery -> App [Scored]
selection user shelf q = do
  today <- utctDay <$> liftIO getCurrentTime
  catalog <- currentCatalog
  view <- traced "load_user" (userView user)
  fits <- maybe (pure Nothing) (topicFits user) q.topicId
  verdicts <- maybe (pure Map.empty) (runDb . Papers.topicVerdicts (userKey user)) q.topicId
  groups <- maybe (pure []) (const (runDb (Library.listGroups user))) q.group
  let chosen = [(p, s) | (p, s) <- listed catalog view (fst <$> fits) verdicts, selects (selectionFor today shelf groups q) s]
  matched <- traced "search" (maybe (pure (map snd chosen)) (searched user q.matching chosen) q.search)
  traced "score_papers" (forced (score today view.weights (isJust q.topicId) (scaleFor today catalog (snd <$> fits)) matched))

searched :: UserId -> Matching -> [(CatalogPaper, Signals)] -> Text -> App [Signals]
searched user matching chosen text = case matching of
  MatchWords -> byWords <$> runDb (Catalog.wordMatches text)
  MatchFullText -> byWords <$> runDb (Catalog.fileMatches user text)
  MatchMeaning -> do
    embedder <- asks envEmbedder
    (model, query) <- liftIO (Embedder.embedQuery embedder text)
    vectors <- currentVectors
    let ids = IntSet.fromList [fromIntegral p.paperId | (p, _) <- chosen]
        closest = Map.fromList (Vectors.nearest meaningHits (\i -> IntSet.member (fromIntegral i) ids) model (Unboxed.fromList query) vectors)
    pure [s {textMatch = Just (max 0 similarity)} | (p, s) <- chosen, Just similarity <- [Map.lookup p.paperId closest]]
  where
    words' = queryWords text
    byWords ids = [s {textMatch = Just (matchScore words' p.titleWords p.authorWords)} | (p, s) <- chosen, Set.member p.paperId ids]

listed :: Catalog -> UserView -> Maybe Fits -> Map Int64 Polarity -> [(CatalogPaper, Signals)]
listed catalog view fits verdicts =
  [ ( p,
      Signals
        { paperId = p.paperId,
          publishedOn = p.publishedOn,
          citationCount = p.citationCount,
          authorReputation = p.authorReputation,
          similarity = fits >>= Fits.fitOf p.paperId <&> \(positive, negative) -> Similarity {positive, negative},
          verdict = Map.lookup p.paperId verdicts,
          entry,
          tier = p.venueKey >>= (`Map.lookup` view.tiers),
          venueKey = p.venueKey,
          textMatch = Nothing
        }
    )
  | p <- Catalog.toList catalog,
    let entry = Map.lookup p.paperId view.entries,
    not p.imported || isJust entry
  ]

scaleFor :: Day -> Catalog -> Maybe (Double, Double) -> Scale
scaleFor today catalog fitScale =
  let CollectionScale {highestRate, bestReputation} = Catalog.collectionScale citationRate today catalog
      (lowestFit, highestFit) = maybe (1, 0) id fitScale
   in Scale {lowestFit, highestFit, highestRate, bestReputation}

withDetails :: [Scored] -> App [(Scored, StoredPaper)]
withDetails scored = do
  details <- runDb (Papers.papersByIds (map (.signals.paperId) scored))
  let byId = Map.fromList [(p.paperId, p) | p <- details]
  pure [(s, p) | s <- scored, Just p <- [Map.lookup s.signals.paperId byId]]

currentCatalog :: App Catalog
currentCatalog = traced "sync_catalog" (synced (.catalog) Catalog.catalogSince Catalog.update Catalog.empty Catalog.size)

currentVectors :: App Vectors
currentVectors = traced "sync_vectors" (synced (.vectors) Catalog.vectorsSince Vectors.update Vectors.empty Vectors.size)

synced ::
  (Cache -> MVar (Maybe (UTCTime, a))) ->
  (Maybe UTCTime -> Session (UTCTime, [change], [Int64])) ->
  ([change] -> [Int64] -> a -> a) ->
  a ->
  (a -> Int) ->
  App a
synced held since apply start count = do
  env <- ask
  liftIO . modifyMVar (held env.envCache) $ \current -> runApp env $ do
    (mark, changed, removed) <- runDb (since (fst <$> current))
    let next = apply changed removed (maybe start snd current)
    _ <- liftIO (evaluate (count next))
    pure (Just (mark, next), next)

topicFits :: UserId -> Int64 -> App (Maybe (Fits, (Double, Double)))
topicFits user topicId = traced "topic_fits" $ do
  env <- ask
  changedAt <- runDb (TopicFits.fitsChangedAt user topicId)
  case changedAt of
    Nothing -> liftIO (modifyMVar_ env.envCache.fits (pure . Map.delete topicId)) $> Nothing
    Just at -> liftIO . modifyMVar env.envCache.fits $ \cached -> case Map.lookup topicId cached of
      Just (seen, held) | seen == at -> pure (cached, Just held)
      _ -> runApp env $ do
        loaded <- runDb (TopicFits.topicFits topicId)
        pure $ case loaded of
          Nothing -> (Map.delete topicId cached, Nothing)
          Just (seen, rows) ->
            let fits = Fits.fromList rows
                held = (fits, fitRange [Similarity {positive, negative} | (_, positive, negative) <- rows])
             in (Map.insert topicId (seen, held) cached, Just held)

userKey :: UserId -> Int64
userKey (UserId key) = key

-- Evaluated within the span that names the work; lazily, it would run inside whatever
-- needs the result first, like the encoding of the next query's parameters.
forced :: [Scored] -> App [Scored]
forced scored = liftIO (evaluate (foldr (\s rest -> s.total `seq` rest) () scored)) $> scored
