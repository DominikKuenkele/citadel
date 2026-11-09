{-# LANGUAGE DeriveAnyClass #-}
-- The domain's enumerations get their JSON and schema here, keeping the domain free of it.
{-# OPTIONS_GHC -Wno-orphans #-}

-- The client's TypeScript types and Zod schemas are generated from this (`task api`).
module Citadel.Web.Json
  ( JsonRoutes (..),
    JsonApi,
    Me (..),
    PaperQuery,
    PaperPage (..),
    PaperItem (..),
    Score (..),
    ScoreComponent (..),
    LibraryEntry (..),
    TopicItem (..),
    GroupItem (..),
    VenueSuggestion (..),
    SeedState (..),
    EntryOutcome (..),
    SeedOutcome (..),
    StatusChange (..),
    StarChange (..),
    SeedChange (..),
    PdfFile (..),
    LibraryShelf (..),
    ImportRequest (..),
    ImportOutcome (..),
    NewGroup (..),
    GroupName (..),
    GroupPlace (..),
    GroupsOutcome (..),
    SeedItem (..),
    NewTopic (..),
    NewSeed (..),
    TopicsState (..),
    RankingWeights (..),
    TierTable (..),
    TierScore (..),
    TierItem (..),
    VenueAlias (..),
    VenueSource (..),
    TierChange (..),
    VenueMerge (..),
    VenueUnmerge (..),
    VenueName (..),
    VenueItem (..),
    VenuesState (..),
    StatusReport (..),
    Readiness (..),
    Progress (..),
    WorkerItem (..),
    SyncChanges (..),
    SyncedPaper (..),
    SyncRequest (..),
    SyncAnswer (..),
    SyncResult (..),
    NewGroupId (..),
    AppToken (..),
    NewToken (..),
    Health (..),
    ClientError (..),
    LoginRequest (..),
    LoginOutcome (..),
    LoginExchange (..),
    TokenOutcome (..),
    openApi,
  )
where

import Citadel.Domain.Library (ReadStatus (..))
import Citadel.Domain.Paper (DatePrecision (..))
import Citadel.Domain.Scoring (Direction (..), Factor (..), Matching (..), SortBy (..))
import Citadel.Domain.Sync (Change (..))
import Citadel.Domain.Topic (Polarity (..))
import Citadel.Domain.Venue (Tier (..))
import Data.Aeson (FromJSON (..), Options (..), SumEncoding (..), ToJSON (..), defaultOptions, genericParseJSON, genericToEncoding, genericToJSON)
import Data.ByteString.Lazy qualified as LBS
import Data.Char (isLower, toLower)
import Data.Int (Int32, Int64)
import Data.List (stripPrefix)
import Data.Maybe (fromMaybe)
import Data.OpenApi (Info (..), OpenApi (..), ToParamSchema (..), ToSchema (..), fromAesonOptions, genericDeclareNamedSchema)
import Data.OpenApi qualified as OpenApi
import Data.Proxy (Proxy (..))
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (Day, UTCTime)
import GHC.Generics (Generic)
import Servant.API
import Servant.OpenApi (toOpenApi)

type JsonApi = "api" :> NamedRoutes JsonRoutes

data JsonRoutes mode = JsonRoutes
  { me :: mode :- "me" :> Get '[JSON] Me,
    papers :: mode :- "papers" :> PaperQuery (Get '[JSON] PaperPage),
    topics :: mode :- "topics" :> Get '[JSON] [TopicItem],
    groups :: mode :- "groups" :> Get '[JSON] [GroupItem],
    venues :: mode :- "venues" :> QueryParam' '[Required, Strict] "q" Text :> Get '[JSON] [VenueSuggestion],
    setStatus :: mode :- "papers" :> Capture "paperId" Int64 :> "status" :> ReqBody '[JSON] StatusChange :> Put '[JSON] EntryOutcome,
    setStar :: mode :- "papers" :> Capture "paperId" Int64 :> "star" :> ReqBody '[JSON] StarChange :> Put '[JSON] EntryOutcome,
    joinGroup :: mode :- "papers" :> Capture "paperId" Int64 :> "groups" :> Capture "groupId" Int64 :> Put '[JSON] EntryOutcome,
    leaveGroup :: mode :- "papers" :> Capture "paperId" Int64 :> "groups" :> Capture "groupId" Int64 :> Delete '[JSON] EntryOutcome,
    setSeed :: mode :- "topics" :> Capture "topicId" Int64 :> "papers" :> Capture "paperId" Int64 :> "seed" :> ReqBody '[JSON] SeedChange :> Put '[JSON] SeedOutcome,
    clearSeed :: mode :- "topics" :> Capture "topicId" Int64 :> "papers" :> Capture "paperId" Int64 :> "seed" :> Delete '[JSON] SeedState,
    pdf :: mode :- "papers" :> Capture "paperId" Int64 :> "pdf" :> Get '[PDF] (Headers '[Header "Content-Disposition" Text] PdfFile),
    importPdf :: mode :- "papers" :> Capture "paperId" Int64 :> "pdf" :> "import" :> Post '[JSON] EntryOutcome,
    uploadPdf :: mode :- "papers" :> Capture "paperId" Int64 :> "pdf" :> ReqBody '[PDF, OctetStream] PdfFile :> Put '[JSON] EntryOutcome,
    removePdf :: mode :- "papers" :> Capture "paperId" Int64 :> "pdf" :> Delete '[JSON] EntryOutcome,
    bibtex :: mode :- "papers" :> Capture "paperId" Int64 :> "bibtex" :> Get '[PlainText] Text,
    -- Of the papers the list with these filters shows.
    listBibtex :: mode :- "bibtex" :> PaperQuery (Get '[PlainText] Text),
    importBibtex :: mode :- "import" :> ReqBody '[JSON] ImportRequest :> Post '[JSON] ImportOutcome,
    createGroup :: mode :- "groups" :> ReqBody '[JSON] NewGroup :> Post '[JSON] GroupsOutcome,
    renameGroup :: mode :- "groups" :> Capture "groupId" Int64 :> "name" :> ReqBody '[JSON] GroupName :> Put '[JSON] GroupsOutcome,
    moveGroup :: mode :- "groups" :> Capture "groupId" Int64 :> "place" :> ReqBody '[JSON] GroupPlace :> Put '[JSON] GroupsOutcome,
    deleteGroup :: mode :- "groups" :> Capture "groupId" Int64 :> Delete '[JSON] GroupsOutcome,
    createTopic :: mode :- "topics" :> ReqBody '[JSON] NewTopic :> Post '[JSON] TopicsState,
    addSeed :: mode :- "topics" :> Capture "topicId" Int64 :> "seeds" :> ReqBody '[JSON] NewSeed :> Post '[JSON] TopicsState,
    weights :: mode :- "settings" :> "weights" :> Get '[JSON] RankingWeights,
    setWeights :: mode :- "settings" :> "weights" :> ReqBody '[JSON] RankingWeights :> Put '[JSON] RankingWeights,
    -- `q` filters the table by venue or proceedings title; the changes answer with it.
    tiers :: mode :- "settings" :> "tiers" :> QueryParam "q" Text :> Get '[JSON] TierTable,
    setTier :: mode :- "settings" :> "tiers" :> QueryParam "q" Text :> ReqBody '[JSON] TierChange :> Put '[JSON] TierTable,
    mergeVenue :: mode :- "settings" :> "tiers" :> "merge" :> QueryParam "q" Text :> ReqBody '[JSON] VenueMerge :> Post '[JSON] TierTable,
    unmergeVenue :: mode :- "settings" :> "tiers" :> "unmerge" :> QueryParam "q" Text :> ReqBody '[JSON] VenueUnmerge :> Post '[JSON] TierTable,
    harvestedVenues :: mode :- "settings" :> "venues" :> Get '[JSON] VenuesState,
    addVenue :: mode :- "settings" :> "venues" :> ReqBody '[JSON] VenueName :> Post '[JSON] VenuesState,
    includeVenue :: mode :- "settings" :> "venues" :> "include" :> ReqBody '[JSON] VenueName :> Post '[JSON] VenuesState,
    excludeVenue :: mode :- "settings" :> "venues" :> "exclude" :> ReqBody '[JSON] VenueName :> Post '[JSON] VenuesState,
    status :: mode :- "status" :> Get '[JSON] StatusReport,
    -- What changed since the revision a device has; 0 for everything.
    syncChanges :: mode :- "sync" :> QueryParam' '[Required, Strict] "since" Int64 :> Get '[JSON] SyncChanges,
    pushChanges :: mode :- "sync" :> ReqBody '[JSON] SyncRequest :> Post '[JSON] SyncAnswer,
    tokens :: mode :- "tokens" :> Get '[JSON] [AppToken],
    -- For clients that can't sign in through the browser, like assistants using the MCP.
    createToken :: mode :- "tokens" :> ReqBody '[JSON] NewToken :> Post '[JSON] TokenOutcome,
    grantLogin :: mode :- "logins" :> ReqBody '[JSON] LoginRequest :> Post '[JSON] LoginOutcome,
    -- Needs no sign-in: the app has none yet, and proves itself with its secret.
    exchangeLogin :: mode :- "logins" :> "token" :> ReqBody '[JSON] LoginExchange :> Post '[JSON] TokenOutcome,
    deleteToken :: mode :- "tokens" :> Capture "tokenId" Int64 :> Delete '[JSON] [AppToken],
    -- Needs no sign-in, for whatever checks that the server is up.
    health :: mode :- "health" :> Get '[JSON] Health,
    -- What went wrong in a client, which otherwise only its own console would know.
    reportClientError :: mode :- "client-errors" :> ReqBody '[JSON] ClientError :> PostNoContent
  }
  deriving stock (Generic)

type PaperQuery api =
  QueryParam "q" Text
    :> QueryParam "match" Matching
    :> QueryParam "days" Integer
    :> QueryParam "from" Day
    :> QueryParam "to" Day
    :> QueryParam "topic" Int64
    :> QueryParam "min" Double
    :> QueryParam "venue" Text
    :> QueryParam "group" Int64
    :> QueryParam "sort" SortBy
    :> QueryParam "dir" Direction
    :> QueryParam "page" Int
    :> QueryParam "shelf" LibraryShelf
    :> QueryFlag "starred"
    :> api

newtype Me = Me {name :: Text}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToSchema)

data PaperPage = PaperPage
  { total :: Int,
    pageSize :: Int,
    papers :: [PaperItem]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToSchema)

data PaperItem = PaperItem
  { paperId :: Int64,
    title :: Text,
    authors :: [Text],
    abstract :: Text,
    comment :: Maybe Text,
    venue :: Maybe Text,
    -- What the venue filter goes by; `venue` is only the name to show.
    venueKey :: Maybe Text,
    publishedOn :: Day,
    datePrecision :: DatePrecision,
    citationCount :: Maybe Int32,
    link :: Maybe Text,
    sourcePdf :: Maybe Text,
    tier :: Tier,
    score :: Score,
    entry :: Maybe LibraryEntry,
    -- How it seeds the topic the list is ranked by.
    seed :: Maybe Polarity
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToSchema)

data Score = Score
  { total :: Double,
    components :: [ScoreComponent],
    -- Orders search results only; not part of the total.
    textMatch :: Maybe Double,
    firstAuthorHIndex :: Maybe Int32,
    lastAuthorHIndex :: Maybe Int32
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToSchema)

-- `raw` is the measure behind the normalized `value` in [0, 1]: cosine, age in days,
-- citations, weighted h-index or tier.
data ScoreComponent = ScoreComponent
  { factor :: Factor,
    raw :: Double,
    value :: Double,
    weight :: Double
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToSchema)

data LibraryEntry = LibraryEntry
  { status :: Maybe ReadStatus,
    starred :: Bool,
    groups :: [Int64],
    hasPdf :: Bool
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToSchema)

data TopicItem = TopicItem
  { topicId :: Int64,
    name :: Text,
    seeds :: [SeedItem]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToSchema)

data SeedItem = SeedItem
  { paperId :: Int64,
    title :: Text,
    link :: Maybe Text,
    polarity :: Polarity,
    hasEmbedding :: Bool
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToSchema)

newtype NewTopic = NewTopic {name :: Text}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (FromJSON, ToSchema)

-- An arXiv or Anthology id, or a link to the paper there.
newtype NewSeed = NewSeed {paper :: Text}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (FromJSON, ToSchema)

-- What a change left, and what the user should read about it, such as why it was refused.
data TopicsState = TopicsState {topics :: [TopicItem], notice :: Maybe Text}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToSchema)

-- Only the ratio between the weights matters; 0 turns a component off.
data RankingWeights = RankingWeights
  { topic :: Double,
    recency :: Double,
    citations :: Double,
    authors :: Double,
    venue :: Double
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (FromJSON, ToSchema)

-- `mergeTargets` are what a venue can be marked the same as.
data TierTable = TierTable {tiers :: [TierItem], tierScores :: [TierScore], mergeTargets :: [Text], notice :: Maybe Text}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToSchema)

data TierScore = TierScore {tier :: Tier, value :: Double}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToSchema)

data TierItem = TierItem
  { venue :: Text,
    example :: Maybe Text,
    papers :: Int64,
    tier :: Maybe Tier,
    -- What it counts as without a tier of its own.
    defaultTier :: Tier,
    -- Anthology venues go by their id, so they can't be marked the same as another.
    mergeable :: Bool,
    aliases :: [VenueAlias]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToSchema)

-- Another source's venue standing for this one; only a manual one can be taken back.
data VenueAlias = VenueAlias
  { source :: VenueSource,
    sourceId :: Text,
    name :: Text,
    manual :: Bool
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToSchema)

data VenueSource = SemanticScholar | OpenAlex
  deriving stock (Eq, Show, Enum, Bounded, Generic)

-- No tier leaves the venue to its default.
data TierChange = TierChange {venue :: Text, tier :: Maybe Tier}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (FromJSON, ToSchema)

data VenueMerge = VenueMerge {venue :: Text, target :: Text}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (FromJSON, ToSchema)

data VenueUnmerge = VenueUnmerge {source :: VenueSource, sourceId :: Text}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (FromJSON, ToSchema)

newtype VenueName = VenueName {name :: Text}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (FromJSON, ToSchema)

data VenuesState = VenuesState {venues :: [VenueItem], notice :: Maybe Text}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToSchema)

-- A venue papers are stored from; included ones are harvested from Semantic Scholar.
data VenueItem = VenueItem
  { name :: Text,
    papers :: Int64,
    mostlyViaAnthology :: Bool,
    included :: Bool,
    harvestedAt :: Maybe UTCTime
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToSchema)

data StatusReport = StatusReport
  { importLimit :: Maybe Int,
    -- The embedder's model, if it could be reached.
    model :: Maybe Text,
    papers :: Int64,
    fromArxiv :: Int64,
    fromAnthology :: Int64,
    fromVenuesOnly :: Int64,
    latestArxiv :: Maybe Day,
    latestAnthology :: Maybe Day,
    readiness :: Readiness,
    embedding :: Progress,
    semanticScholar :: Progress,
    openAlex :: Progress,
    citations :: Progress,
    -- The last run of each kind of background work, by its stage name.
    workers :: [WorkerItem],
    venues :: [VenueItem]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToSchema)

-- Each adds up to all papers.
data Readiness = Readiness {ready :: Int64, embeddedOnly :: Int64, knownOnly :: Int64, neither :: Int64}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToSchema)

data Progress = Progress {done :: Int64, retryLater :: Int64, due :: Int64, notApplicable :: Int64}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToSchema)

-- Without `finishedAt` the worker has not run yet.
data WorkerItem = WorkerItem {stage :: Text, label :: Text, rhythm :: Text, finishedAt :: Maybe UTCTime, failure :: Maybe Text}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToSchema)

data SyncChanges = SyncChanges
  { revision :: Int64,
    papers :: [SyncedPaper],
    -- No longer in the library.
    removed :: [Int64],
    -- The whole tree, which is small.
    groups :: [GroupItem]
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToSchema)

-- `pdf` is the SHA-256 of the stored PDF, for telling whether a device has it.
data SyncedPaper = SyncedPaper {paper :: PaperItem, pdf :: Maybe Text}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToSchema)

newtype SyncRequest = SyncRequest {changes :: [Change]}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (FromJSON, ToSchema)

-- A result per change, in the same order.
data SyncAnswer = SyncAnswer {results :: [SyncResult], newGroups :: [NewGroupId]}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToSchema)

data SyncResult = SyncApplied | SyncRefused {reason :: Text}
  deriving stock (Eq, Show, Generic)

-- The real id of a group a device created under a temporary one.
data NewGroupId = NewGroupId {temporary :: Int64, groupId :: Int64}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToSchema)

-- A device signed in with a token of its own.
newtype Health = Health {database :: Text}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToSchema)

data ClientError = ClientError {message :: Text, page :: Text, platform :: Text}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (FromJSON, ToSchema)

data AppToken = AppToken {tokenId :: Int64, name :: Text, createdAt :: UTCTime, lastSeenAt :: Maybe UTCTime}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToSchema)

newtype NewToken = NewToken {name :: Text}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (FromJSON, ToSchema)

-- `challenge` is the SHA-256, in hex, of a secret the app keeps; `returnTo` is where the app
-- waits for the code.
data LoginRequest = LoginRequest {device :: Text, challenge :: Text, returnTo :: Text}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (FromJSON, ToSchema)

data LoginOutcome = LoginGranted {redirect :: Text} | LoginRefused {reason :: Text}
  deriving stock (Eq, Show, Generic)

data LoginExchange = LoginExchange {code :: Text, verifier :: Text}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (FromJSON, ToSchema)

data TokenOutcome = TokenIssued {token :: Text} | TokenRefused {reason :: Text}
  deriving stock (Eq, Show, Generic)

-- In the tree's order, parents before their children.
data GroupItem = GroupItem
  { groupId :: Int64,
    parentId :: Maybe Int64,
    name :: Text,
    depth :: Int,
    path :: [Text],
    -- With those of its subgroups, as the group shows them.
    papers :: Int
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToSchema)

data VenueSuggestion = VenueSuggestion
  { venue :: Text,
    example :: Maybe Text,
    papers :: Int64
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToSchema)

newtype SeedState = SeedState {seed :: Maybe Polarity}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToSchema)

-- A change can be refused for a reason the user should read, e.g. a source without the PDF.
-- Left: the paper is no longer in the library.
data EntryOutcome = EntryChanged {entry :: LibraryEntry} | EntryLeft | EntryRefused {reason :: Text}
  deriving stock (Eq, Show, Generic)

data SeedOutcome = SeedChanged {seed :: Polarity} | SeedRefused {reason :: Text}
  deriving stock (Eq, Show, Generic)

-- No status takes the paper off the reading list and the read papers.
newtype StatusChange = StatusChange {status :: Maybe ReadStatus}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (FromJSON, ToSchema)

newtype StarChange = StarChange {starred :: Bool}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (FromJSON, ToSchema)

newtype SeedChange = SeedChange {polarity :: Polarity}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (FromJSON, ToSchema)

newtype PdfFile = PdfFile LBS.ByteString

instance ToSchema PdfFile where
  declareNamedSchema _ = pure (OpenApi.NamedSchema Nothing mempty {OpenApi._schemaType = Just OpenApi.OpenApiString, OpenApi._schemaFormat = Just "binary"})

data PDF

instance Accept PDF where
  contentType _ = "application/pdf"

instance MimeRender PDF PdfFile where
  mimeRender _ (PdfFile content) = content

-- Browsers send an uploaded file with its own type.
instance MimeUnrender PDF PdfFile where
  mimeUnrender _ = Right . PdfFile

instance MimeUnrender OctetStream PdfFile where
  mimeUnrender p = fmap PdfFile . mimeUnrender p

-- Without one, a list shows all papers rather than the library's.
data LibraryShelf = WholeLibrary | ReadingList | ReadPapers
  deriving stock (Eq, Show, Enum, Bounded)

data ImportRequest = ImportRequest
  { bibtex :: Text,
    -- The group open when importing.
    group :: Maybe Int64
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (FromJSON, ToSchema)

data ImportOutcome
  = ImportDone
      { matched :: Int,
        created :: Int,
        withoutIdentifier :: Int,
        -- What each entry that couldn't be read starts with, or its key.
        unreadable :: [Text]
      }
  | ImportRefused {reason :: Text}
  deriving stock (Eq, Show, Generic)

data NewGroup = NewGroup {name :: Text, parent :: Maybe Int64}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (FromJSON, ToSchema)

newtype GroupName = GroupName {name :: Text}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (FromJSON, ToSchema)

-- Where a group was dropped: under which parent, at which index among its children.
data GroupPlace = GroupPlace {parent :: Maybe Int64, position :: Int}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (FromJSON, ToSchema)

data GroupsOutcome = GroupsChanged {groups :: [GroupItem]} | GroupsRefused {reason :: Text}
  deriving stock (Eq, Show, Generic)

-- Missing values are left out: the description has them optional, which a null doesn't match.
recordOptions :: Options
recordOptions = defaultOptions {omitNothingFields = True}

enumOptions :: Options
enumOptions = defaultOptions {constructorTagModifier = lowerFirst . dropSuffix "Precision"}
  where
    lowerFirst = \case
      c : rest -> toLower c : rest
      [] -> []
    dropSuffix suffix name = maybe name reverse (stripPrefix (reverse suffix) (reverse name))

instance ToJSON Factor where toJSON = genericToJSON enumOptions; toEncoding = genericToEncoding enumOptions

instance ToJSON Tier where toJSON = genericToJSON enumOptions; toEncoding = genericToEncoding enumOptions

instance ToJSON DatePrecision where toJSON = genericToJSON enumOptions; toEncoding = genericToEncoding enumOptions

instance ToJSON ReadStatus where toJSON = genericToJSON enumOptions; toEncoding = genericToEncoding enumOptions

instance ToJSON Polarity where toJSON = genericToJSON enumOptions; toEncoding = genericToEncoding enumOptions

instance ToJSON VenueSource where toJSON = genericToJSON enumOptions; toEncoding = genericToEncoding enumOptions

instance ToSchema Factor where declareNamedSchema = genericDeclareNamedSchema (fromAesonOptions enumOptions)

instance ToSchema Tier where declareNamedSchema = genericDeclareNamedSchema (fromAesonOptions enumOptions)

instance ToSchema DatePrecision where declareNamedSchema = genericDeclareNamedSchema (fromAesonOptions enumOptions)

instance ToSchema ReadStatus where declareNamedSchema = genericDeclareNamedSchema (fromAesonOptions enumOptions)

instance ToSchema Polarity where declareNamedSchema = genericDeclareNamedSchema (fromAesonOptions enumOptions)

instance ToSchema VenueSource where declareNamedSchema = genericDeclareNamedSchema (fromAesonOptions enumOptions)

sortNames :: [(SortBy, Text)]
sortNames = [(ByTotal, "total"), (ByTopic, "topic"), (ByText, "text"), (ByRecency, "recency"), (ByCitations, "citations"), (ByAuthors, "authors"), (ByVenue, "venue")]

matchingNames :: [(Matching, Text)]
matchingNames = [(MatchWords, "words"), (MatchMeaning, "meaning"), (MatchFullText, "fulltext")]

instance FromHttpApiData Matching where
  parseQueryParam t = maybe (Left ("unknown matching " <> t)) Right (lookup t [(n, m) | (m, n) <- matchingNames])

instance ToHttpApiData Matching where
  toQueryParam m = fromMaybe "words" (lookup m matchingNames)

instance ToParamSchema Matching where
  toParamSchema _ = enumSchema (map snd matchingNames)

directionNames :: [(Direction, Text)]
directionNames = [(Descending, "desc"), (Ascending, "asc")]

instance FromHttpApiData SortBy where
  parseQueryParam t = maybe (Left ("unknown sort order " <> t)) Right (lookup t [(n, s) | (s, n) <- sortNames])

instance ToHttpApiData SortBy where
  toQueryParam s = fromMaybe "total" (lookup s sortNames)

instance ToParamSchema SortBy where
  toParamSchema _ = enumSchema (map snd sortNames)

instance FromHttpApiData Direction where
  parseQueryParam t = maybe (Left ("unknown direction " <> t)) Right (lookup t [(n, d) | (d, n) <- directionNames])

instance ToHttpApiData Direction where
  toQueryParam d = fromMaybe "desc" (lookup d directionNames)

instance ToParamSchema Direction where
  toParamSchema _ = enumSchema (map snd directionNames)

enumSchema :: [Text] -> OpenApi.Schema
enumSchema names = mempty {OpenApi._schemaType = Just OpenApi.OpenApiString, OpenApi._schemaEnum = Just (map (toJSON . Text.unpack) names)}

openApi :: OpenApi
openApi = (toOpenApi (Proxy @JsonApi)) {_openApiInfo = mempty {_infoTitle = "Citadel", _infoVersion = "1"}}

instance ToJSON Me where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON PaperPage where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON PaperItem where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON Score where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON ScoreComponent where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON LibraryEntry where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON TopicItem where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON GroupItem where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON VenueSuggestion where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON SeedState where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance FromJSON ReadStatus where parseJSON = genericParseJSON enumOptions

instance FromJSON Polarity where parseJSON = genericParseJSON enumOptions

instance FromJSON Tier where parseJSON = genericParseJSON enumOptions

instance FromJSON VenueSource where parseJSON = genericParseJSON enumOptions

instance ToJSON StatusChange where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON StarChange where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON SeedChange where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

-- {"outcome": "changed", ...fields} or {"outcome": "refused", "reason": ...}.
outcomeOptions :: Options
outcomeOptions =
  recordOptions
    { sumEncoding = TaggedObject {tagFieldName = "outcome", contentsFieldName = "contents"},
      constructorTagModifier = \name -> case dropWhile isLower (drop 1 name) of
        c : rest -> toLower c : rest
        [] -> name
    }

instance ToJSON EntryOutcome where
  toJSON = genericToJSON outcomeOptions
  toEncoding = genericToEncoding outcomeOptions

instance ToJSON SeedOutcome where
  toJSON = genericToJSON outcomeOptions
  toEncoding = genericToEncoding outcomeOptions

instance ToSchema EntryOutcome where declareNamedSchema = genericDeclareNamedSchema (fromAesonOptions outcomeOptions)

instance ToSchema SeedOutcome where declareNamedSchema = genericDeclareNamedSchema (fromAesonOptions outcomeOptions)

instance ToJSON ImportOutcome where
  toJSON = genericToJSON outcomeOptions
  toEncoding = genericToEncoding outcomeOptions

instance ToSchema ImportOutcome where declareNamedSchema = genericDeclareNamedSchema (fromAesonOptions outcomeOptions)

instance ToJSON GroupsOutcome where
  toJSON = genericToJSON outcomeOptions
  toEncoding = genericToEncoding outcomeOptions

instance ToJSON TokenOutcome where
  toJSON = genericToJSON outcomeOptions
  toEncoding = genericToEncoding outcomeOptions

-- {"change": "setStar", ...fields}, which a device sends as it is.
changeOptions :: Options
changeOptions =
  recordOptions
    { sumEncoding = TaggedObject {tagFieldName = "change", contentsFieldName = "contents"},
      constructorTagModifier = \case
        c : rest -> toLower c : rest
        [] -> []
    }

instance ToJSON Change where
  toJSON = genericToJSON changeOptions
  toEncoding = genericToEncoding changeOptions

instance FromJSON Change where parseJSON = genericParseJSON changeOptions

instance ToSchema Change where declareNamedSchema = genericDeclareNamedSchema (fromAesonOptions changeOptions)

instance ToJSON SyncResult where
  toJSON = genericToJSON outcomeOptions
  toEncoding = genericToEncoding outcomeOptions

instance ToSchema SyncResult where declareNamedSchema = genericDeclareNamedSchema (fromAesonOptions outcomeOptions)

instance ToSchema TokenOutcome where declareNamedSchema = genericDeclareNamedSchema (fromAesonOptions outcomeOptions)

instance ToJSON LoginOutcome where
  toJSON = genericToJSON outcomeOptions
  toEncoding = genericToEncoding outcomeOptions

instance ToSchema LoginOutcome where declareNamedSchema = genericDeclareNamedSchema (fromAesonOptions outcomeOptions)

instance ToSchema GroupsOutcome where declareNamedSchema = genericDeclareNamedSchema (fromAesonOptions outcomeOptions)

instance ToJSON ImportRequest where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON NewGroup where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON GroupName where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON GroupPlace where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

shelfNames :: [(LibraryShelf, Text)]
shelfNames = [(WholeLibrary, "library"), (ReadingList, "reading-list"), (ReadPapers, "read")]

instance FromHttpApiData LibraryShelf where
  parseQueryParam t = maybe (Left ("unknown shelf " <> t)) Right (lookup t [(n, s) | (s, n) <- shelfNames])

instance ToHttpApiData LibraryShelf where
  toQueryParam s = fromMaybe "library" (lookup s shelfNames)

instance ToParamSchema LibraryShelf where
  toParamSchema _ = enumSchema (map snd shelfNames)

instance ToJSON SeedItem where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON NewTopic where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON NewSeed where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON TopicsState where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON RankingWeights where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON TierScore where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON TierTable where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON TierItem where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON VenueAlias where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON TierChange where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON VenueMerge where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON VenueUnmerge where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON VenueName where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON VenuesState where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON VenueItem where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON StatusReport where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON Readiness where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON Progress where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON WorkerItem where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON ClientError where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON Health where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON AppToken where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON NewToken where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON LoginRequest where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON LoginExchange where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON SyncChanges where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON SyncedPaper where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON SyncRequest where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON SyncAnswer where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON NewGroupId where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions
