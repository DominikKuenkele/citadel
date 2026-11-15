module Citadel.Web.Server (application) where

import Citadel.App (App, Env (..), runApp)
import Citadel.Db (runDb)
import Citadel.Db.AppTokens (AppToken (..))
import Citadel.Db.AppTokens qualified as AppTokens
import Citadel.Db.Library qualified as Library
import Citadel.Db.Papers (Progress (..), Readiness (..), Stats (..))
import Citadel.Db.Runs (Run (..))
import Citadel.Db.Runs qualified as Runs
import Citadel.Db.Topics qualified as Topics
import Citadel.Db.Users qualified as Users
import Citadel.Db.VenueTiers (SourceVenue (..), TierRow (..))
import Citadel.Db.VenueTiers qualified as VenueTiers
import Citadel.Db.Venues (VenueRow (..))
import Citadel.Db.Venues qualified as Venues
import Citadel.Db.Weights qualified as Weights
import Citadel.Domain.Library (Entry (..), Group (..), ReadStatus (..), Shelf (..), groupCounts, groupPath, groupTree, holdsAnything, withStar, withStatus)
import Citadel.Domain.Paper (PaperRef (..), StoredPaper (..), parsePaperRef)
import Citadel.Domain.Scoring (Component (..), Direction (..), ListQuery (..), Matching (..), Scored (..), Signals (..), SortBy (..), Weights (..), pageSize, sortFor)
import Citadel.Domain.Topic (Seed (..), Topic (..))
import Citadel.Domain.User (User (..), UserId)
import Citadel.Domain.Venue (Tier (Workshop), ratedTier, tierValue)
import Citadel.Pipeline.AppTokens qualified as Pipeline.AppTokens
import Citadel.Pipeline.BibTeX qualified as Pipeline.BibTeX
import Citadel.Pipeline.Import (ImportSummary (..))
import Citadel.Pipeline.Import qualified as Pipeline.Import
import Citadel.Pipeline.Ingest (Step (..), steps)
import Citadel.Pipeline.Library qualified as Pipeline.Library
import Citadel.Pipeline.Papers (listPapers, selectedPapers)
import Citadel.Pipeline.Pdfs qualified as Pipeline.Pdfs
import Citadel.Pipeline.Status (currentStats)
import Citadel.Pipeline.Sync qualified as Pipeline.Sync
import Citadel.Pipeline.Topics qualified as Pipeline
import Citadel.Pipeline.Venues qualified as Pipeline.Venues
import Citadel.Telemetry (count, logError, setHttpRoute)
import Citadel.Web.Api (Api, Routes (..))
import Citadel.Web.Json (JsonRoutes (..), Me (..))
import Citadel.Web.Json qualified as Json
import Citadel.Web.Links (paperUrl, pdfUrl)
import Citadel.Web.Mcp qualified as Mcp
import Control.Applicative ((<|>))
import Control.Monad (join, mfilter)
import Control.Monad.Except (ExceptT (..))
import Control.Monad.Reader (asks)
import Data.Functor ((<&>))
import Data.Int (Int64)
import Data.List (find)
import Data.Map.Strict qualified as Map
import Data.Maybe (fromMaybe, isJust, isNothing, listToMaybe)
import Data.Proxy (Proxy (..))
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (decodeUtf8, encodeUtf8)
import Data.Time (Day)
import Network.HTTP.Types (hAllow, methodPost, status404, status405, status415)
import Network.HTTP.Types.URI (urlEncode)
import Network.Wai (Application, pathInfo, requestMethod, responseLBS)
import Network.Wai.Application.Static (defaultWebAppSettings, staticApp)
import Servant (Handler (..), NoContent (..), ServerError (..), Tagged (..), WithStatus (..), addHeader, err401, err404, hoistServer, respond, serve)
import Servant.Server.Generic (AsServerT)
import UnliftIO.Exception (throwIO, try)
import WaiAppStatic.Types (LookupResult (..), MaxAge (..), StaticSettings (..), unsafeToPiece)

application :: Env -> Application
application env = serve api (hoistServer api (Handler . ExceptT . try @_ @ServerError . runApp env) (server env.envWebDir))
  where
    api = Proxy @Api

-- The user is only looked up by the handlers that need one, so static files don't hit the db.
server :: FilePath -> Maybe Text -> Maybe Text -> Maybe Text -> Routes (AsServerT App)
server webDir subject username authorization =
  Routes
    { api = jsonRoutes,
      mcp = \message -> do
        answered <- Mcp.answer signedIn jsonRoutes message
        -- After the tools, whose handlers name their own routes.
        setHttpRoute "/api/mcp"
        maybe (respond (WithStatus @202 NoContent)) (respond . WithStatus @200) answered,
      mcpEvents = Tagged $ \request answer -> do
        setHttpRoute "/api/mcp"
        answer $
          if requestMethod request == methodPost
            then responseLBS status415 [] ""
            else responseLBS status405 [(hAllow, "POST")] "",
      app = Tagged (clientApp webDir)
    }
  where
    jsonRoutes =
      JsonRoutes
        { me = do
            setHttpRoute "/api/me"
            User _ viewer <- signedIn
            pure Me {name = viewer},
          papers = \search match days from to topic minFit venue group sort direction page shelf starred -> do
            setHttpRoute "/api/papers"
            User user _ <- signedIn
            (total, rows) <- listPapers user (libraryShelf shelf starred) (listQuery search match days from to topic minFit venue group sort direction page)
            pure Json.PaperPage {total, pageSize, papers = map (uncurry paperItem) rows},
          listBibtex = \search match days from to topic minFit venue group sort direction page shelf starred -> do
            setHttpRoute "/api/bibtex"
            User user _ <- signedIn
            entries <- Pipeline.BibTeX.bibtexFor user =<< selectedPapers user (libraryShelf shelf starred) (listQuery search match days from to topic minFit venue group sort direction page)
            pure (Text.intercalate "\n\n" entries <> "\n"),
          importBibtex = \request -> do
            setHttpRoute "/api/import"
            User user _ <- signedIn
            Pipeline.Import.importBibtex user request.group request.bibtex <&> \case
              Left reason -> Json.ImportRefused {reason}
              Right summary -> Json.ImportDone {matched = summary.matched, created = summary.created, withoutIdentifier = summary.withoutIdentifier, unreadable = summary.unreadable},
          createGroup = \request -> do
            setHttpRoute "/api/groups"
            User user _ <- signedIn
            groupsAfter user =<< Pipeline.Library.createGroup user request.parent request.name,
          renameGroup = \groupId request -> do
            setHttpRoute "/api/groups/{groupId}/name"
            User user _ <- signedIn
            groupsAfter user =<< Pipeline.Library.renameGroup user groupId request.name,
          moveGroup = \groupId request -> do
            setHttpRoute "/api/groups/{groupId}/place"
            User user _ <- signedIn
            groupsAfter user =<< Pipeline.Library.moveGroup user groupId request.parent request.position,
          deleteGroup = \groupId -> do
            setHttpRoute "/api/groups/{groupId}"
            User user _ <- signedIn
            Pipeline.Library.deleteGroup user groupId
            groupsAfter user (Right ()),
          topics = do
            setHttpRoute "/api/topics"
            User user _ <- signedIn
            (.topics) <$> topicsState user Nothing,
          groups = do
            setHttpRoute "/api/groups"
            User user _ <- signedIn
            groupItems user,
          venues = \text -> do
            setHttpRoute "/api/venues"
            _ <- signedIn
            map (\(venue, example, papers) -> Json.VenueSuggestion {venue, example, papers}) <$> Pipeline.Venues.venuesMatching text,
          setStatus = \paperId change -> do
            setHttpRoute "/api/papers/{paperId}/status"
            User user _ <- signedIn
            changed =<< Pipeline.Library.changeEntry user paperId (withStatus change.status),
          setStar = \paperId change -> do
            setHttpRoute "/api/papers/{paperId}/star"
            User user _ <- signedIn
            changed =<< Pipeline.Library.changeEntry user paperId (withStar change.starred),
          joinGroup = \paperId groupId -> membership paperId groupId True,
          leaveGroup = \paperId groupId -> membership paperId groupId False,
          setSeed = \topicId paperId change -> do
            setHttpRoute "/api/topics/{topicId}/papers/{paperId}/seed"
            User user _ <- signedIn
            Pipeline.seedPaper user topicId paperId change.polarity >>= \case
              Just _ -> pure Json.SeedChanged {seed = change.polarity}
              Nothing -> pure Json.SeedRefused {reason = "There is no such topic."},
          clearSeed = \topicId paperId -> do
            setHttpRoute "/api/topics/{topicId}/papers/{paperId}/seed"
            User user _ <- signedIn
            Pipeline.unseedPaper user topicId paperId
            pure Json.SeedState {seed = Nothing},
          pdf = \paperId -> do
            setHttpRoute "/api/papers/{paperId}/pdf"
            User user _ <- signedIn
            (content, name) <- maybe (throwIO err404) pure =<< Pipeline.Pdfs.openPdf Pipeline.Pdfs.Served user paperId
            pure (addHeader (inlineAs name) (Json.PdfFile content)),
          originalPdf = \paperId -> do
            setHttpRoute "/api/papers/{paperId}/pdf/original"
            User user _ <- signedIn
            (content, name) <- maybe (throwIO err404) pure =<< Pipeline.Pdfs.openPdf Pipeline.Pdfs.Original user paperId
            pure (addHeader (inlineAs name) (Json.PdfFile content)),
          importPdf = \paperId -> do
            setHttpRoute "/api/papers/{paperId}/pdf/import"
            User user _ <- signedIn
            either refused changed =<< Pipeline.Pdfs.importPdf user paperId,
          uploadPdf = \paperId (Json.PdfFile content) -> do
            setHttpRoute "/api/papers/{paperId}/pdf"
            User user _ <- signedIn
            either refused changed =<< Pipeline.Pdfs.uploadPdf user paperId content,
          removePdf = \paperId -> do
            setHttpRoute "/api/papers/{paperId}/pdf"
            User user _ <- signedIn
            changed =<< Pipeline.Pdfs.removePdf user paperId,
          uploadAnnotations = \paperId annotates (Json.Annotations content) -> do
            setHttpRoute "/api/papers/{paperId}/remarkable"
            User user _ <- signedIn
            either refused changed =<< Pipeline.Pdfs.uploadAnnotations user paperId annotates content,
          bibtex = \paperId -> do
            setHttpRoute "/api/papers/{paperId}/bibtex"
            User user _ <- signedIn
            maybe (throwIO err404) pure . listToMaybe =<< Pipeline.BibTeX.bibtexFor user [paperId],
          createTopic = \request -> do
            setHttpRoute "/api/topics"
            User user _ <- signedIn
            let name = Text.strip request.name
            if Text.null name
              then topicsState user (Just "Topic name is empty.")
              else runDb (Topics.createTopic user name) >> topicsState user Nothing,
          addSeed = \topicId request -> do
            setHttpRoute "/api/topics/{topicId}/seeds"
            User user _ <- signedIn
            case parsePaperRef request.paper of
              Nothing -> topicsState user (Just ("Not an arXiv or ACL Anthology id: " <> request.paper))
              Just ref -> do
                found <- Pipeline.addSeed user topicId ref
                topicsState user (if found then Nothing else Just (notFound ref <> request.paper)),
          weights = do
            setHttpRoute "/api/settings/weights"
            User user _ <- signedIn
            rankingWeights <$> runDb (Weights.loadWeights user),
          setWeights = \change -> do
            setHttpRoute "/api/settings/weights"
            User user _ <- signedIn
            let saved = Weights {topic = max 0 change.topic, citations = max 0 change.citations, authors = max 0 change.authors, venue = max 0 change.venue}
            runDb (Weights.saveWeights user saved)
            pure (rankingWeights saved),
          tiers = \search -> do
            setHttpRoute "/api/settings/tiers"
            _ <- signedIn
            tierTable search Nothing,
          setTier = \search change -> do
            setHttpRoute "/api/settings/tiers"
            _ <- signedIn
            runDb (VenueTiers.setTier change.venue change.tier)
            tierTable search Nothing,
          mergeVenue = \search merge -> do
            setHttpRoute "/api/settings/tiers/merge"
            _ <- signedIn
            result <- Pipeline.Venues.mergeVenue merge.venue (Text.strip merge.target)
            tierTable search (either Just (const Nothing) result),
          unmergeVenue = \search unmerge -> do
            setHttpRoute "/api/settings/tiers/unmerge"
            _ <- signedIn
            Pipeline.Venues.unmergeVenue (sourceName unmerge.source) unmerge.sourceId
            tierTable search Nothing,
          harvestedVenues = do
            setHttpRoute "/api/settings/venues"
            _ <- signedIn
            venuesState Nothing,
          addVenue = \request -> do
            setHttpRoute "/api/settings/venues"
            _ <- signedIn
            venuesState . Just . either id id =<< Pipeline.Venues.addVenue request.name,
          includeVenue = \request -> do
            setHttpRoute "/api/settings/venues/include"
            _ <- signedIn
            venuesState . either Just (const Nothing) =<< Pipeline.Venues.includeVenue request.name,
          excludeVenue = \request -> do
            setHttpRoute "/api/settings/venues/exclude"
            _ <- signedIn
            runDb (Venues.exclude request.name)
            venuesState Nothing,
          status = do
            setHttpRoute "/api/status"
            _ <- signedIn
            importLimit <- asks envImportLimit
            (model, stats) <- currentStats
            runs <- runDb Runs.lastRuns
            venues <- Pipeline.Venues.venueOverview
            pure
              Json.StatusReport
                { importLimit,
                  model,
                  papers = stats.papers,
                  fromArxiv = stats.fromArxiv,
                  fromAnthology = stats.fromAnthology,
                  fromVenuesOnly = stats.fromVenuesOnly,
                  latestArxiv = stats.latestArxiv,
                  latestAnthology = stats.latestAnthology,
                  readiness =
                    Json.Readiness
                      { ready = stats.readiness.ready,
                        embeddedOnly = stats.readiness.embeddedOnly,
                        knownOnly = stats.readiness.knownOnly,
                        neither = stats.readiness.neither
                      },
                  embedding = progress stats.embedding,
                  semanticScholar = progress stats.semanticScholar,
                  openAlex = progress stats.openAlex,
                  citations = progress stats.citations,
                  workers =
                    [ Json.WorkerItem {stage = step.name, label = step.label, rhythm = step.rhythm, finishedAt = (.finishedAt) <$> run, failure = run >>= (.failure)}
                    | step <- steps,
                      let run = find (\r -> r.stage == step.name) runs
                    ],
                  venues = map venueItem [v | v <- venues, v.included]
                },
          syncChanges = \since -> do
            setHttpRoute "/api/sync"
            User user _ <- signedIn
            changes <- Pipeline.Sync.pull user since
            groups <- groupItems user
            pure
              Json.SyncChanges
                { revision = changes.revision,
                  papers = [Json.SyncedPaper {paper = paperItem scored paper, pdf} | (scored, paper, pdf) <- changes.papers],
                  removed = changes.removed,
                  groups
                },
          pushChanges = \request -> do
            setHttpRoute "/api/sync"
            User user _ <- signedIn
            (results, created) <- Pipeline.Sync.apply user request.changes
            pure
              Json.SyncAnswer
                { results = map (maybe Json.SyncApplied Json.SyncRefused) results,
                  newGroups = [Json.NewGroupId {temporary, groupId} | (temporary, groupId) <- Map.toList created]
                },
          tokens = do
            setHttpRoute "/api/tokens"
            User user _ <- signedIn
            tokenItems user,
          grantLogin = \request -> do
            setHttpRoute "/api/logins"
            inBrowser Json.LoginRefused {reason = "Apps are signed in from the browser."} $ \user ->
              Pipeline.AppTokens.grantLogin user request.device request.challenge request.returnTo <&> \case
                Left reason -> Json.LoginRefused {reason}
                Right redirect -> Json.LoginGranted {redirect},
          exchangeLogin = \request -> do
            setHttpRoute "/api/logins/token"
            Pipeline.AppTokens.exchangeLogin request.code request.verifier <&> \case
              Left reason -> Json.TokenRefused {reason}
              Right token -> Json.TokenIssued {token},
          createToken = \request -> do
            setHttpRoute "/api/tokens"
            inBrowser Json.TokenRefused {reason = "Tokens are created in the browser."} $ \user ->
              Pipeline.AppTokens.createToken user request.name <&> \case
                Left reason -> Json.TokenRefused {reason}
                Right token -> Json.TokenIssued {token},
          deleteToken = \tokenId -> do
            setHttpRoute "/api/tokens/{tokenId}"
            User user _ <- signedIn
            runDb (AppTokens.remove user tokenId)
            tokenItems user,
          health = do
            setHttpRoute "/api/health"
            Json.Health {database = "ok"} <$ runDb Runs.ping,
          reportClientError = \report -> do
            setHttpRoute "/api/client-errors"
            User _ name <- signedIn
            let cut = Text.take 2000
            logError ("Client error on " <> cut report.platform <> " for " <> name <> " at " <> cut report.page <> ": " <> cut report.message)
            count "citadel.client.errors" [("platform", Text.take 20 report.platform)]
            pure NoContent
        }
    groupItems user = do
      groups <- runDb (Library.listGroups user)
      counts <- groupCounts groups <$> runDb (Library.groupMembers user)
      pure [Json.GroupItem {groupId = g.groupId, parentId = g.parentId, name = g.name, depth, path = groupPath groups g.groupId, papers = Map.findWithDefault 0 g.groupId counts} | (depth, g) <- groupTree groups]
    groupsAfter user = \case
      Left reason -> pure Json.GroupsRefused {reason}
      Right () -> Json.GroupsChanged <$> groupItems user
    membership paperId groupId member = do
      setHttpRoute "/api/papers/{paperId}/groups/{groupId}"
      User user _ <- signedIn
      Pipeline.Library.setMembership user paperId groupId member >>= \case
        Just entry -> changed entry
        Nothing -> refused "There is no such group."
    changed entry = pure (if holdsAnything entry then Json.EntryChanged {entry = libraryEntry entry} else Json.EntryLeft)
    refused reason = pure Json.EntryRefused {reason}
    inlineAs name =
      "inline; filename=\"" <> Text.map (\c -> if c < ' ' || c > '~' || c == '"' || c == '\\' then '_' else c) name <> "\"; filename*=UTF-8''" <> decodeUtf8 (urlEncode False (encodeUtf8 name))
    tierTable search notice = do
      rows <- Pipeline.Venues.tierRows (mfilter (not . Text.null) (Text.strip <$> search))
      mergeTargets <- Pipeline.Venues.mergeTargets
      pure Json.TierTable {tiers = map tierItem rows, tierScores = [Json.TierScore {tier, value = tierValue tier} | tier <- [minBound .. maxBound]], mergeTargets, notice}
    venuesState notice = do
      venues <- Pipeline.Venues.venueOverview
      pure Json.VenuesState {venues = map venueItem venues, notice}
    tokenItems user = map (\t -> Json.AppToken {tokenId = t.tokenId, name = t.name, createdAt = t.createdAt, lastSeenAt = t.lastSeenAt}) <$> runDb (AppTokens.list user)
    -- What hands out tokens takes a user signed in through the browser: a token that could get
    -- others would outlast its own revocation.
    inBrowser :: a -> (UserId -> App a) -> App a
    inBrowser refusal grant = case authorization of
      Just _ -> pure refusal
      Nothing -> signedIn >>= \(User user _) -> grant user
    -- A request with a token goes by the token alone: the apps' requests bypass the auth proxy,
    -- so nothing vouches for its headers on them.
    signedIn = case authorization of
      Just header -> maybe (throwIO err401) pure =<< Pipeline.AppTokens.userForHeader header
      Nothing -> do
        devUser <- asks envDevUser
        case subject <|> devUser of
          Nothing -> throwIO err401
          Just s -> runDb (Users.signIn s (fromMaybe s (username <|> devUser)))

notFound :: PaperRef -> Text
notFound = \case
  ByArxiv _ -> "Not found on arXiv: "
  ByAcl _ -> "Not in the ACL Anthology: "

topicsState :: UserId -> Maybe Text -> App Json.TopicsState
topicsState user notice = do
  topics <- runDb (Topics.listTopics user)
  seeds <- runDb (Topics.listSeeds user)
  pure
    Json.TopicsState
      { topics =
          [ Json.TopicItem
              { topicId = t.topicId,
                name = t.name,
                seeds = [Json.SeedItem {paperId = seed.paperId, title = seed.title, link = paperUrl seed.ids, polarity = seed.polarity, hasEmbedding = seed.hasEmbedding} | seed <- seeds, seed.topicId == t.topicId]
              }
          | t <- topics
          ],
        notice
      }

rankingWeights :: Weights -> Json.RankingWeights
rankingWeights w = Json.RankingWeights {topic = w.topic, citations = w.citations, authors = w.authors, venue = w.venue}

tierItem :: TierRow -> Json.TierItem
tierItem row =
  Json.TierItem
    { venue = row.venue,
      example = row.example,
      papers = row.papers,
      tier = row.tier,
      defaultTier = Workshop,
      mergeable = not row.inAnthology,
      aliases = [Json.VenueAlias {source = if alias.source == "s2" then Json.SemanticScholar else Json.OpenAlex, sourceId = alias.sourceId, name = alias.name, manual = alias.manual} | alias <- row.aliases]
    }

sourceName :: Json.VenueSource -> Text
sourceName = \case
  Json.SemanticScholar -> "s2"
  Json.OpenAlex -> "openalex"

venueItem :: VenueRow -> Json.VenueItem
venueItem v = Json.VenueItem {name = v.name, papers = v.papers, mostlyViaAnthology = v.viaAnthology * 2 > v.papers, included = v.included, harvestedAt = v.harvestedAt}

progress :: Progress -> Json.Progress
progress p = Json.Progress {done = p.done, retryLater = p.retryLater, due = p.due, notApplicable = p.notApplicable}

-- Revalidated every time (max-age 0, by ETag), since index.html names the current build.
clientApp :: FilePath -> Application
clientApp dir request answer = case pathInfo request of
  "api" : _ -> answer (responseLBS status404 [] "")
  _ -> staticApp settings {ssLookupFile = lookupOrIndex, ssMaxAge = MaxAgeSeconds 0} request answer
  where
    settings = defaultWebAppSettings dir
    lookupOrIndex pieces =
      ssLookupFile settings pieces >>= \case
        LRNotFound -> ssLookupFile settings [unsafeToPiece "index.html"]
        found -> pure found

paperItem :: Scored -> StoredPaper -> Json.PaperItem
paperItem scored paper =
  Json.PaperItem
    { paperId = paper.paperId,
      title = paper.title,
      authors = paper.authors,
      abstract = paper.abstract,
      comment = paper.comment,
      venue = paper.venue,
      venueKey = scored.signals.venueKey,
      publishedOn = paper.publishedOn,
      datePrecision = paper.datePrecision,
      citationCount = paper.citationCount,
      link = paperUrl paper.ids,
      sourcePdf = pdfUrl paper.ids,
      tier = ratedTier scored.signals.tier (isJust scored.signals.venueKey),
      score =
        Json.Score
          { total = scored.total,
            components = [Json.ScoreComponent {factor = c.factor, raw = c.raw, value = c.value, weight = c.weight} | c <- scored.components],
            textMatch = scored.signals.textMatch,
            firstAuthorHIndex = join (listToMaybe paper.authorHIndexes),
            lastAuthorHIndex = case paper.authorHIndexes of
              _ : _ : _ -> join (lastMaybe paper.authorHIndexes)
              _ -> Nothing
          },
      entry = libraryEntry <$> scored.signals.entry,
      seed = scored.signals.verdict
    }

libraryEntry :: Entry -> Json.LibraryEntry
libraryEntry e = Json.LibraryEntry {status = e.status, starred = e.starred, groups = Set.toList e.groups, hasPdf = e.hasPdf}

lastMaybe :: [a] -> Maybe a
lastMaybe = foldr (\x rest -> Just (fromMaybe x rest)) Nothing

listQuery :: Maybe Text -> Maybe Matching -> Maybe Integer -> Maybe Day -> Maybe Day -> Maybe Int64 -> Maybe Double -> Maybe Text -> Maybe Int64 -> Maybe SortBy -> Maybe Direction -> Maybe Int -> ListQuery
listQuery search match days from to topic minFit venue group sort direction page =
  ListQuery
    { search = searched,
      matching = fromMaybe MatchWords match,
      days,
      from,
      to,
      topicId = topic,
      minRelevance = minFit,
      venue = mfilter (not . Text.null) (Text.strip <$> venue),
      group,
      sortBy = sortFor searched sort,
      direction = fromMaybe Descending direction,
      page = max 1 (fromMaybe 1 page)
    }
  where
    searched = mfilter (not . Text.null) (Text.strip <$> search)

libraryShelf :: Maybe Json.LibraryShelf -> Bool -> Maybe Shelf
libraryShelf shelf starredOnly
  | isNothing shelf && not starredOnly = Nothing
  | otherwise =
      Just
        Shelf
          { wanted = case shelf of
              Just Json.ReadingList -> Just ToRead
              Just Json.ReadPapers -> Just HaveRead
              _ -> Nothing,
            starredOnly
          }
