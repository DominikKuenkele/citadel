module Citadel.Web.Server (application) where

import Citadel.App (App, Env (..), runApp)
import Citadel.Db (runDb)
import Citadel.Db.Library qualified as Library
import Citadel.Db.Papers qualified as Papers
import Citadel.Db.Runs qualified as Runs
import Citadel.Db.Topics qualified as Topics
import Citadel.Db.Users qualified as Users
import Citadel.Db.VenueTiers qualified as VenueTiers
import Citadel.Db.Venues qualified as Venues
import Citadel.Db.Weights qualified as Weights
import Citadel.Domain.Library (ReadStatus (..), Shelf (..), parseStatus, withNote, withStar, withStatus)
import Citadel.Domain.Paper (PaperRef (..), parsePaperRef)
import Citadel.Domain.Scoring (ListQuery (..), Weights (..))
import Citadel.Domain.Topic (Polarity (..), Topic (..))
import Citadel.Domain.User (User (..), UserId)
import Citadel.Domain.Venue (parseTier)
import Citadel.Pipeline.BibTeX qualified as Pipeline.BibTeX
import Citadel.Pipeline.Import (ImportSummary (..))
import Citadel.Pipeline.Import qualified as Pipeline.Import
import Citadel.Pipeline.Library qualified as Pipeline.Library
import Citadel.Pipeline.Papers (listPapers, selectedPapers)
import Citadel.Pipeline.Pdfs qualified as Pipeline.Pdfs
import Citadel.Pipeline.Topics qualified as Pipeline
import Citadel.Pipeline.Venues qualified as Pipeline.Venues
import Citadel.Sources.Embedder qualified as Embedder
import Citadel.Telemetry (setHttpRoute)
import Citadel.Web.Api (Api, GroupForm (..), ImportForm (..), MembershipForm (..), MergeForm (..), MoveForm (..), NoteForm (..), RenameForm (..), Routes (..), SeedForm (..), SeedTopicForm (..), StarForm (..), StatusForm (..), TierForm (..), TopicForm (..), UnmergeForm (..), VenueForm (..), WeightsForm (..))
import Citadel.Web.Controls (groupChips, libraryControls, seedControls, seededAs)
import Citadel.Web.Json (JsonRoutes (..), Me (..))
import Citadel.Web.ListQuery (parseListQuery)
import Citadel.Web.Pages.Library (libraryPage, shelfName, shelfPath, shelves)
import Citadel.Web.Pages.Papers (papersPage)
import Citadel.Web.Pages.Settings (settingsPage, tierRow, tierTable, venuesSection, weightsForm)
import Citadel.Web.Pages.Status (statusPage)
import Citadel.Web.Pages.Topics (topicsList, topicsPage)
import Citadel.Web.PaperList qualified as PaperList
import Control.Applicative ((<|>))
import Control.Monad (join, mfilter)
import Control.Monad.Except (ExceptT (..))
import Control.Monad.Reader (asks, liftIO)
import Data.ByteString.Lazy qualified as LBS
import Data.Foldable (find)
import Data.Int (Int64)
import Data.Maybe (fromMaybe, listToMaybe)
import Data.Proxy (Proxy (..))
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (decodeUtf8, encodeUtf8)
import Lucid (Html)
import Network.HTTP.Types.URI (urlEncode)
import Network.Wai (Application)
import Network.Wai.Application.Static (defaultWebAppSettings, staticApp)
import Servant (Handler (..), ServerError (..), Tagged (..), addHeader, err400, err401, err404, err409, hoistServer, serve, serveDirectoryWith)
import Servant.Server.Generic (AsServerT)
import Text.Read (readMaybe)
import UnliftIO.Exception (throwIO, try, tryAny)
import WaiAppStatic.Types (LookupResult (..), MaxAge (..), StaticSettings (..), unsafeToPiece)

application :: Env -> Application
application env = serve api (hoistServer api (Handler . ExceptT . try @_ @ServerError . runApp env) (server env.envWebDir))
  where
    api = Proxy @Api

-- The user is only looked up by the handlers that need one, so static files don't hit the db.
server :: FilePath -> Maybe Text -> Maybe Text -> Routes (AsServerT App)
server webDir subject username =
  Routes
    { api =
        JsonRoutes
          { me = do
              setHttpRoute "/api/me"
              User _ viewer <- signedIn
              pure Me {name = viewer}
          },
      app = Tagged (clientApp webDir),
      papers = \query -> do
        setHttpRoute "/"
        let q = parseListQuery query
        User user viewer <- signedIn
        topics <- runDb (Topics.listTopics user)
        groups <- runDb (Library.listGroups user)
        (total, rows) <- listPapers user Nothing q
        pure (papersPage viewer topics groups q total rows),
      library = shelfList WholeLibrary,
      readingList = shelfList (WithStatus ToRead),
      readPapers = shelfList (WithStatus HaveRead),
      starred = shelfList StarredOnly,
      topics = do
        setHttpRoute "/topics"
        User user viewer <- signedIn
        topicsPage viewer <$> runDb (Topics.listTopics user) <*> runDb (Topics.listSeeds user),
      createTopic = \form -> do
        setHttpRoute "/topics"
        User user _ <- signedIn
        let name = Text.strip form.name
        if Text.null name then topicsFragment user (Just "Topic name is empty.") else runDb (Topics.createTopic user name) >> topicsFragment user Nothing,
      addSeed = \topicId form -> do
        setHttpRoute "/topics/{topicId}/seeds"
        User user _ <- signedIn
        case parsePaperRef form.paper of
          Nothing -> topicsFragment user (Just ("Not an arXiv or ACL Anthology id: " <> form.paper))
          Just ref -> do
            found <- Pipeline.addSeed user topicId ref
            topicsFragment user (if found then Nothing else Just (notFound ref <> form.paper)),
      removeSeed = \topicId paperId -> do
        setHttpRoute "/topics/{topicId}/seeds/{paperId}"
        User user _ <- signedIn
        runDb (Topics.deleteSeed user topicId paperId)
        topicsFragment user Nothing,
      more = \topicId paperId -> do
        setHttpRoute "/topics/{topicId}/papers/{paperId}/more"
        signedIn >>= \(User user _) -> setSeed user topicId paperId Positive,
      less = \topicId paperId -> do
        setHttpRoute "/topics/{topicId}/papers/{paperId}/less"
        signedIn >>= \(User user _) -> setSeed user topicId paperId Negative,
      clearSeed = \topicId paperId -> do
        setHttpRoute "/topics/{topicId}/papers/{paperId}/seed"
        User user _ <- signedIn
        runDb (Topics.deleteSeed user topicId paperId)
        pure (seedControls topicId paperId Nothing),
      seedPaper = \paperId form -> do
        setHttpRoute "/papers/{paperId}/seed"
        User user _ <- signedIn
        maybe mempty (seededAs . (.name)) <$> Pipeline.seedPaper user form.topic paperId Positive,
      setStatus = \paperId form -> do
        setHttpRoute "/papers/{paperId}/status"
        User user _ <- signedIn
        -- Only an empty status clears it; an unknown one must not.
        status <- maybe (throwIO err400) pure (if Text.null form.status then Just Nothing else Just <$> parseStatus form.status)
        libraryControls paperId <$> Pipeline.Library.changeEntry user paperId (withStatus status),
      setStar = \paperId form -> do
        setHttpRoute "/papers/{paperId}/star"
        User user _ <- signedIn
        libraryControls paperId <$> Pipeline.Library.changeEntry user paperId (withStar form.starred),
      importBibtex = \form -> do
        setHttpRoute "/library/import"
        User user _ <- signedIn
        result <- Pipeline.Import.importBibtex user (readMaybe (Text.unpack form.group)) form.bibtex
        either refuse (pure . importSummary) result,
      paperPdf = \paperId -> do
        setHttpRoute "/papers/{paperId}/pdf"
        User user _ <- signedIn
        (content, name) <- maybe (throwIO err404) pure =<< Pipeline.Pdfs.openPdf user paperId
        pure (addHeader (inlineAs name) content),
      importPdf = \paperId -> do
        setHttpRoute "/papers/{paperId}/pdf/import"
        User user _ <- signedIn
        either refuse (pure . libraryControls paperId) =<< Pipeline.Pdfs.importPdf user paperId,
      uploadPdf = \paperId content -> do
        setHttpRoute "/papers/{paperId}/pdf"
        User user _ <- signedIn
        either refuse (pure . libraryControls paperId) =<< Pipeline.Pdfs.uploadPdf user paperId content,
      removePdf = \paperId -> do
        setHttpRoute "/papers/{paperId}/pdf"
        User user _ <- signedIn
        libraryControls paperId <$> Pipeline.Pdfs.removePdf user paperId,
      paperBibtex = \paperId -> do
        setHttpRoute "/papers/{paperId}/bibtex"
        User user _ <- signedIn
        entries <- Pipeline.BibTeX.bibtexFor user [paperId]
        maybe (throwIO err404) pure (listToMaybe entries),
      exportBibtex = \query -> do
        setHttpRoute "/library/export.bib"
        User user _ <- signedIn
        let q = parseListQuery query
            shelf = fromMaybe WholeLibrary (find ((== join (lookup "shelf" query)) . Just . encodeUtf8 . shelfName) shelves)
        entries <- Pipeline.BibTeX.bibtexFor user =<< selectedPapers user (Just shelf) q
        pure (Text.intercalate "\n\n" entries <> "\n"),
      setMembership = \paperId form -> do
        setHttpRoute "/papers/{paperId}/groups"
        User user _ <- signedIn
        entry <- maybe (throwIO err404) pure =<< Pipeline.Library.setMembership user paperId form.group form.member
        groups <- runDb (Library.listGroups user)
        pure (groupChips groups paperId entry),
      -- The tree changes in the browser, which reloads the page on success; a refusal answers
      -- with its reason.
      createGroup = \form -> do
        setHttpRoute "/library/groups"
        User user _ <- signedIn
        refusedWith =<< Pipeline.Library.createGroup user (readMaybe (Text.unpack form.parent)) form.name,
      renameGroup = \groupId form -> do
        setHttpRoute "/library/groups/{groupId}"
        User user _ <- signedIn
        refusedWith =<< Pipeline.Library.renameGroup user groupId form.name,
      moveGroup = \groupId form -> do
        setHttpRoute "/library/groups/{groupId}/move"
        User user _ <- signedIn
        refusedWith =<< Pipeline.Library.moveGroup user groupId (readMaybe (Text.unpack form.parent)) form.position,
      deleteGroup = \groupId -> do
        setHttpRoute "/library/groups/{groupId}"
        User user _ <- signedIn
        mempty <$ Pipeline.Library.deleteGroup user groupId,
      saveNote = \paperId form -> do
        setHttpRoute "/papers/{paperId}/note"
        User user _ <- signedIn
        _ <- Pipeline.Library.changeEntry user paperId (withNote form.note)
        pure "Saved",
      status = do
        setHttpRoute "/status"
        User _ viewer <- signedIn
        importLimit <- asks envImportLimit
        -- Without the embedder, the page still shows, counting vectors of any model.
        model <- asks envEmbedder >>= fmap (either (const Nothing) Just) . tryAny . liftIO . Embedder.currentModel
        statusPage viewer importLimit model <$> runDb (Papers.stats model) <*> runDb Runs.lastRuns <*> runDb Venues.overview,
      settings = do
        setHttpRoute "/settings"
        User user viewer <- signedIn
        settingsPage viewer <$> runDb (Weights.loadWeights user) <*> runDb (VenueTiers.tierRows Nothing) <*> runDb VenueTiers.mergeTargets <*> runDb Venues.overview,
      saveSettings = \form -> do
        setHttpRoute "/settings"
        let weights = Weights {topic = max 0 form.topic, recency = max 0 form.recency, citations = max 0 form.citations, authors = max 0 form.authors, venue = max 0 form.venue}
        User user _ <- signedIn
        runDb (Weights.saveWeights user weights)
        pure (weightsForm True weights),
      -- The URLs carry no version, so a long max-age would keep old CSS after a
      -- deploy; max-age=0 makes browsers revalidate via ETag and mostly get a 304.
      includeVenue = \form -> do
        setHttpRoute "/settings/venues/include"
        result <- Pipeline.Venues.includeVenue form.name
        venuesSection (either Just (const Nothing) result) <$> runDb Venues.overview,
      excludeVenue = \form -> do
        setHttpRoute "/settings/venues/exclude"
        runDb (Venues.exclude form.name)
        venuesSection Nothing <$> runDb Venues.overview,
      addVenue = \form -> do
        setHttpRoute "/settings/venues/add"
        result <- Pipeline.Venues.addVenue form.name
        venuesSection (Just (either id id result)) <$> runDb Venues.overview,
      tiers = \search -> do
        setHttpRoute "/settings/tiers"
        tierTable Nothing <$> runDb (VenueTiers.tierRows (searchTerm search)),
      setTier = \form -> do
        setHttpRoute "/settings/tiers"
        runDb (VenueTiers.setTier form.venue (parseTier form.tier))
        rows <- runDb (VenueTiers.tierRows (Just form.venue))
        pure (foldMap (tierRow True) [r | r <- rows, r.venue == form.venue]),
      mergeVenue = \form -> do
        setHttpRoute "/settings/tiers/merge"
        result <- Pipeline.Venues.mergeVenue form.venue (Text.strip form.target)
        tierTable (either Just (const Nothing) result) <$> runDb (VenueTiers.tierRows (searchTerm form.q)),
      unmergeVenue = \form -> do
        setHttpRoute "/settings/tiers/unmerge"
        Pipeline.Venues.unmergeVenue form.source form.sourceId
        tierTable Nothing <$> runDb (VenueTiers.tierRows (searchTerm form.q)),
      -- `path` is the list the suggestions link back to.
      venueSuggestions = \query -> do
        setHttpRoute "/venue-suggestions"
        _ <- signedIn
        let q = parseListQuery query
            path = fromMaybe "/" (find (\p -> Just (encodeUtf8 p) == join (lookup "path" query)) ("/" : map shelfPath shelves))
        rows <- maybe (pure []) (runDb . VenueTiers.venuesMatching) q.venue
        pure (PaperList.venueSuggestions path q [(venue, example, fromIntegral papers) | (venue, example, papers) <- rows]),
      static = serveDirectoryWith (defaultWebAppSettings "static") {ssMaxAge = MaxAgeSeconds 0}
    }
  where
    importSummary summary =
      Text.unlines $
        [ "Imported " <> count (summary.matched + summary.created) "entry" "entries" <> ": " <> showText summary.matched <> " already in Citadel, " <> showText summary.created <> " new" <> (if summary.withoutIdentifier > 0 then " (" <> showText summary.withoutIdentifier <> " without an Anthology id, arXiv id or DOI)" else "") <> "."
        ]
          <> [count (length summary.unreadable) "entry" "entries" <> " couldn't be read: " <> Text.intercalate ", " (take 10 summary.unreadable) <> (if length summary.unreadable > 10 then ", …" else "") | not (null summary.unreadable)]
    count n one many = showText n <> " " <> (if n == 1 then one else many)
    refuse message = throwIO err409 {errBody = LBS.fromStrict (encodeUtf8 message)}
    -- The name as it is where the browser can take it, in ASCII where it can't.
    inlineAs name =
      "inline; filename=\"" <> Text.map (\c -> if c < ' ' || c > '~' || c == '"' || c == '\\' then '_' else c) name <> "\"; filename*=UTF-8''" <> decodeUtf8 (urlEncode False (encodeUtf8 name))
    refusedWith = either refuse (const (pure mempty))
    searchTerm search = mfilter (not . Text.null) (Text.strip <$> search)
    shelfList shelf query = do
      setHttpRoute (shelfPath shelf)
      let q = parseListQuery query
      User user viewer <- signedIn
      topics <- runDb (Topics.listTopics user)
      groups <- runDb (Library.listGroups user)
      (total, rows) <- listPapers user (Just shelf) q
      pure (libraryPage viewer shelf topics groups q total rows)
    signedIn = do
      devUser <- asks envDevUser
      case subject <|> devUser of
        Nothing -> throwIO err401
        Just s -> runDb (Users.signIn s (fromMaybe s (username <|> devUser)))

notFound :: PaperRef -> Text
notFound = \case
  ByArxiv _ -> "Not found on arXiv: "
  ByAcl _ -> "Not in the ACL Anthology: "

topicsFragment :: UserId -> Maybe Text -> App (Html ())
topicsFragment user message = topicsList message <$> runDb (Topics.listTopics user) <*> runDb (Topics.listSeeds user)

setSeed :: UserId -> Int64 -> Int64 -> Polarity -> App (Html ())
setSeed user topicId paperId polarity = do
  _ <- Pipeline.seedPaper user topicId paperId polarity
  pure (seedControls topicId paperId (Just polarity))

showText :: (Show a) => a -> Text
showText = Text.pack . show

-- The client's files; any other path gets index.html, as the client routes in the browser.
-- Revalidated every time (max-age 0, by ETag), since index.html names the current build.
clientApp :: FilePath -> Application
clientApp dir = staticApp settings {ssLookupFile = lookupOrIndex, ssMaxAge = MaxAgeSeconds 0}
  where
    settings = defaultWebAppSettings dir
    lookupOrIndex pieces =
      ssLookupFile settings pieces >>= \case
        LRNotFound -> ssLookupFile settings [unsafeToPiece "index.html"]
        found -> pure found
