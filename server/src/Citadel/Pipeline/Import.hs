module Citadel.Pipeline.Import (ImportSummary (..), importBibtex) where

import Citadel.App (App)
import Citadel.Db (runDb)
import Citadel.Db.Imports qualified as Imports
import Citadel.Db.Library qualified as Library
import Citadel.Db.Papers qualified as Papers
import Citadel.Domain.BibFile (BibEntry (..), Item (Comment, Unreadable), jabrefGroups, parseBibFile)
import Citadel.Domain.BibFile qualified as BibFile
import Citadel.Domain.Import (ImportedPaper (..), importedPaper, mergeInto)
import Citadel.Domain.Library (Entry (..), Group (..), inGroup, withStar, withStatus)
import Citadel.Domain.User (UserId)
import Citadel.Pipeline.Ingest (mergeDuplicates)
import Citadel.Telemetry (logInfo, traced)
import Control.Applicative ((<|>))
import Control.Monad (foldM, unless, when)
import Data.Bifunctor (first)
import Data.Int (Int64)
import Data.Map.Strict qualified as Map
import Data.Maybe (isJust, isNothing)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as Text

data ImportSummary = ImportSummary
  { matched :: Int,
    created :: Int,
    withoutIdentifier :: Int,
    unreadable :: [Text]
  }

-- Every entry ends up in some group, which keeps it in the library until it is taken out.
importBibtex :: UserId -> Maybe Int64 -> Text -> App (Either Text ImportSummary)
importBibtex user target text = traced "import_bibtex" $ do
  groups <- runDb (Library.listGroups user)
  if maybe False (`notElem` map (.groupId) groups) target
    then pure (Left "There is no such group.")
    else do
      let items = parseBibFile text
          entries = [e | BibFile.Entry e <- items]
          papers = [(e, importedPaper e) | e <- entries]
          tree = concat [jabrefGroups c | Comment c <- items]
      byName <- rebuildTree user target tree
      (keys, _) <- runDb (Library.lookUpKeys user [])
      (summary, _, _) <- foldM importOne (ImportSummary 0 0 0 [u | Unreadable u <- items], keys, byName) [p | (_, Just p) <- papers]
      let result = summary {unreadable = summary.unreadable <> [e.key | (e, Nothing) <- papers]}
      merged <- mergeDuplicates
      unless (null merged) $ runDb (Papers.refreshDerived merged)
      logInfo ("BibTeX import: " <> Text.pack (show result.matched) <> " matched, " <> Text.pack (show result.created) <> " new, " <> Text.pack (show (length result.unreadable)) <> " unreadable")
      pure (Right result)
  where
    importOne (summary, taken, byName) p = do
      found <- runDb (Imports.matchingPapers p)
      existing <- case mergeInto found of
        Just (kept, dups) -> Just kept <$ unless (null dups) (runDb (Imports.requestMerge kept dups))
        Nothing -> pure Nothing
      paperId <- maybe (runDb (Imports.insertImported p)) pure existing
      runDb (Imports.saveEntry user paperId p.written)
      let free = not (Text.null p.key) && p.key `Set.notMember` taken
      when free $ runDb (Library.adoptKey user paperId p.key)
      (groupIds, byName') <- case (p.groups, target) of
        ([], Just group) -> pure ([group], byName)
        ([], Nothing) -> placed byName (Nothing, "Imported")
        (names, _) -> foldM (\(ids, known) name -> first (ids <>) <$> placed known (target, name)) ([], byName) names
      let marks entry =
            withStar (entry.starred || p.starred) (withStatus (entry.status <|> p.status) (foldr (`inGroup` True) entry groupIds))
      _ <- runDb (Library.change user paperId marks)
      let counted
            | isJust existing = summary {matched = summary.matched + 1}
            | isNothing p.aclId && isNothing p.arxivId && isNothing p.doi = summary {created = summary.created + 1, withoutIdentifier = summary.withoutIdentifier + 1}
            | otherwise = summary {created = summary.created + 1}
      pure (counted, if free then Set.insert p.key taken else taken, byName')
    placed known (parent, name) = case Map.lookup name known of
      Just group -> pure ([group], known)
      Nothing -> (\group -> ([group], Map.insert name group known)) <$> ensureGroup user parent name

rebuildTree :: UserId -> Maybe Int64 -> [(Int, Text)] -> App (Map.Map Text Int64)
rebuildTree user target tree = snd <$> foldM place ([], Map.empty) tree
  where
    place (parents, byName) (depth, name) = do
      let parentsHere = take (depth - 1) parents
          parent = case parentsHere of
            [] -> target
            _ -> Just (last parentsHere)
      groupId <- ensureGroup user parent name
      pure (parentsHere <> [groupId], Map.insertWith (\_ old -> old) name groupId byName)

ensureGroup :: UserId -> Maybe Int64 -> Text -> App Int64
ensureGroup user parent name = do
  groups <- runDb (Library.listGroups user)
  case [g.groupId | g <- groups, g.parentId == parent, g.name == name] of
    existing : _ -> pure existing
    [] -> runDb (Library.createGroup user parent name) >>= maybe (ensureGroup user parent name) pure
