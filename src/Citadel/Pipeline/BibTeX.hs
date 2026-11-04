module Citadel.Pipeline.BibTeX (bibtexFor) where

import Citadel.App (App)
import Citadel.Db (runDb)
import Citadel.Db.Library qualified as Library
import Citadel.Db.Papers qualified as Papers
import Citadel.Domain.BibTeX (entryFor, keyCandidates, provisionalEntry, settled, sourceOf, uniqueKey)
import Citadel.Domain.User (UserId)
import Citadel.Telemetry (traced)
import Data.Int (Int64)
import Data.List (mapAccumL)
import Data.Map.Strict qualified as Map
import Data.Set qualified as Set
import Data.Text (Text)

-- The entries of those of the papers that are in the user's library, in the given order.
-- A paper gets its citation key the first time it is cited and keeps it; one still
-- waiting for its Anthology entry gets a provisional key that isn't kept.
bibtexFor :: UserId -> [Int64] -> App [Text]
bibtexFor user papers = traced "bibtex_for" $ do
  cited <- Map.fromList <$> runDb (Papers.citedPapers papers)
  let keyFor used paper = uniqueKey used (keyCandidates (sourceOf paper))
      give used (paperId, paper) = let key = keyFor used paper in (Set.insert key used, (paperId, key))
      choose taken missing = snd (mapAccumL give taken [(paperId, paper) | paperId <- missing, Just paper <- [Map.lookup paperId cited], settled paper])
  (taken, keys) <- runDb (Library.assignKeys user (filter (`Map.member` cited) papers) choose)
  let render used (stored, paper) = case stored of
        Just key -> (used, entryFor key (sourceOf paper))
        Nothing -> let key = keyFor used paper in (Set.insert key used, provisionalEntry key (sourceOf paper))
  pure (snd (mapAccumL render taken [(stored, paper) | (paperId, stored) <- keys, Just paper <- [Map.lookup paperId cited]]))
