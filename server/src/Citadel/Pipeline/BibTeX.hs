module Citadel.Pipeline.BibTeX (bibtexFor, Key (..), currentKeys) where

import Citadel.App (App)
import Citadel.Db (runDb)
import Citadel.Db.Library qualified as Library
import Citadel.Db.Papers qualified as Papers
import Citadel.Domain.BibTeX (CitedPaper (..), entryFor, keyCandidates, provisionalEntry, settled, sourceOf, uniqueKey)
import Citadel.Domain.User (UserId)
import Citadel.Telemetry (traced)
import Data.Int (Int64)
import Data.List (mapAccumL)
import Data.Map.Strict qualified as Map
import Data.Set (Set)
import Data.Set qualified as Set
import Data.Text (Text)
import Hasql.Session (Session)

bibtexFor :: UserId -> [Int64] -> App [Text]
bibtexFor user papers = traced "bibtex_for" $ map (\(_, key, paper) -> render key paper) <$> keysFor user papers
  where
    render key paper
      | key.kept = entryFor key.text (sourceOf paper)
      | otherwise = provisionalEntry key.text (sourceOf paper)

data Key = Key {text :: Text, kept :: Bool}

keysFor :: UserId -> [Int64] -> App [(Int64, Key, CitedPaper)]
keysFor user = keysWith user (Library.assignKeys user)

currentKeys :: UserId -> [Int64] -> App [(Int64, Key, CitedPaper)]
currentKeys user = keysWith user (\papers _ -> Library.lookUpKeys user papers)

keysWith :: UserId -> ([Int64] -> (Set Text -> [Int64] -> [(Int64, Text)]) -> Session (Set Text, [(Int64, Maybe Text)])) -> [Int64] -> App [(Int64, Key, CitedPaper)]
keysWith user keysOf papers = do
  cited <- Map.fromList <$> runDb (Papers.citedPapers user papers)
  let keyFor used paper = uniqueKey used (keyCandidates (sourceOf paper))
      give used (paperId, paper) = let key = keyFor used paper in (Set.insert key used, (paperId, key))
      choose taken missing = snd (mapAccumL give taken [(paperId, paper) | paperId <- missing, Just paper <- [Map.lookup paperId cited], settled paper])
  (taken, keys) <- runDb (keysOf (filter (`Map.member` cited) papers) choose)
  let withKey used (paperId, stored, paper) = case stored of
        Just key -> (used, (paperId, Key key True, paper))
        Nothing -> let key = keyFor used paper in (Set.insert key used, (paperId, Key key False, paper))
  pure (snd (mapAccumL withKey taken [(paperId, stored, paper) | (paperId, stored) <- keys, Just paper <- [Map.lookup paperId cited]]))
