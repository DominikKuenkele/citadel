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
    EntryState (..),
    SeedState (..),
    EntryOutcome (..),
    SeedOutcome (..),
    StatusChange (..),
    StarChange (..),
    NoteChange (..),
    SeedChange (..),
    PdfFile (..),
    LibraryShelf (..),
    ImportRequest (..),
    ImportOutcome (..),
    NewGroup (..),
    GroupName (..),
    GroupPlace (..),
    GroupsOutcome (..),
    openApi,
  )
where

import Citadel.Domain.Library (ReadStatus (..))
import Citadel.Domain.Paper (DatePrecision (..))
import Citadel.Domain.Scoring (Direction (..), Factor (..), SortBy (..))
import Citadel.Domain.Topic (Polarity (..))
import Citadel.Domain.Venue (Tier (..))
import Citadel.Web.Html (PDF)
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
import Data.Time (Day)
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
    setStatus :: mode :- "papers" :> Capture "paperId" Int64 :> "status" :> ReqBody '[JSON] StatusChange :> Put '[JSON] EntryState,
    setStar :: mode :- "papers" :> Capture "paperId" Int64 :> "star" :> ReqBody '[JSON] StarChange :> Put '[JSON] EntryState,
    setNote :: mode :- "papers" :> Capture "paperId" Int64 :> "note" :> ReqBody '[JSON] NoteChange :> Put '[JSON] EntryState,
    joinGroup :: mode :- "papers" :> Capture "paperId" Int64 :> "groups" :> Capture "groupId" Int64 :> Put '[JSON] EntryOutcome,
    leaveGroup :: mode :- "papers" :> Capture "paperId" Int64 :> "groups" :> Capture "groupId" Int64 :> Delete '[JSON] EntryOutcome,
    setSeed :: mode :- "topics" :> Capture "topicId" Int64 :> "papers" :> Capture "paperId" Int64 :> "seed" :> ReqBody '[JSON] SeedChange :> Put '[JSON] SeedOutcome,
    clearSeed :: mode :- "topics" :> Capture "topicId" Int64 :> "papers" :> Capture "paperId" Int64 :> "seed" :> Delete '[JSON] SeedState,
    pdf :: mode :- "papers" :> Capture "paperId" Int64 :> "pdf" :> Get '[PDF] (Headers '[Header "Content-Disposition" Text] PdfFile),
    importPdf :: mode :- "papers" :> Capture "paperId" Int64 :> "pdf" :> "import" :> Post '[JSON] EntryOutcome,
    uploadPdf :: mode :- "papers" :> Capture "paperId" Int64 :> "pdf" :> ReqBody '[PDF, OctetStream] PdfFile :> Put '[JSON] EntryOutcome,
    removePdf :: mode :- "papers" :> Capture "paperId" Int64 :> "pdf" :> Delete '[JSON] EntryState,
    bibtex :: mode :- "papers" :> Capture "paperId" Int64 :> "bibtex" :> Get '[PlainText] Text,
    -- Of the papers the list with these filters shows.
    listBibtex :: mode :- "bibtex" :> PaperQuery (Get '[PlainText] Text),
    importBibtex :: mode :- "import" :> ReqBody '[JSON] ImportRequest :> Post '[JSON] ImportOutcome,
    createGroup :: mode :- "groups" :> ReqBody '[JSON] NewGroup :> Post '[JSON] GroupsOutcome,
    renameGroup :: mode :- "groups" :> Capture "groupId" Int64 :> "name" :> ReqBody '[JSON] GroupName :> Put '[JSON] GroupsOutcome,
    moveGroup :: mode :- "groups" :> Capture "groupId" Int64 :> "place" :> ReqBody '[JSON] GroupPlace :> Put '[JSON] GroupsOutcome,
    deleteGroup :: mode :- "groups" :> Capture "groupId" Int64 :> Delete '[JSON] GroupsOutcome
  }
  deriving stock (Generic)

type PaperQuery api =
  QueryParam "q" Text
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
    note :: Maybe Text,
    groups :: [Int64],
    hasPdf :: Bool
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToSchema)

data TopicItem = TopicItem
  { topicId :: Int64,
    name :: Text
  }
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToSchema)

-- In the tree's order, parents before their children.
data GroupItem = GroupItem
  { groupId :: Int64,
    parentId :: Maybe Int64,
    name :: Text,
    depth :: Int,
    path :: [Text]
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

-- A paper that leaves the library comes back without an entry.
newtype EntryState = EntryState {entry :: Maybe LibraryEntry}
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

newtype NoteChange = NoteChange {note :: Text}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (FromJSON, ToSchema)

newtype SeedChange = SeedChange {polarity :: Polarity}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (FromJSON, ToSchema)

newtype PdfFile = PdfFile LBS.ByteString

instance ToSchema PdfFile where
  declareNamedSchema _ = pure (OpenApi.NamedSchema Nothing mempty {OpenApi._schemaType = Just OpenApi.OpenApiString, OpenApi._schemaFormat = Just "binary"})

instance MimeRender PDF PdfFile where
  mimeRender p (PdfFile content) = mimeRender p content

instance MimeUnrender PDF PdfFile where
  mimeUnrender p = fmap PdfFile . mimeUnrender p

instance MimeUnrender OctetStream PdfFile where
  mimeUnrender p = fmap PdfFile . mimeUnrender p

-- Without one, a list shows all papers rather than the library's.
data LibraryShelf = WholeLibrary | ReadingList | ReadPapers | StarredPapers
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

instance ToSchema Factor where declareNamedSchema = genericDeclareNamedSchema (fromAesonOptions enumOptions)

instance ToSchema Tier where declareNamedSchema = genericDeclareNamedSchema (fromAesonOptions enumOptions)

instance ToSchema DatePrecision where declareNamedSchema = genericDeclareNamedSchema (fromAesonOptions enumOptions)

instance ToSchema ReadStatus where declareNamedSchema = genericDeclareNamedSchema (fromAesonOptions enumOptions)

instance ToSchema Polarity where declareNamedSchema = genericDeclareNamedSchema (fromAesonOptions enumOptions)

sortNames :: [(SortBy, Text)]
sortNames = [(ByTotal, "total"), (ByTopic, "topic"), (ByText, "text"), (ByRecency, "recency"), (ByCitations, "citations"), (ByAuthors, "authors"), (ByVenue, "venue")]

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

instance ToJSON EntryState where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON SeedState where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance FromJSON ReadStatus where parseJSON = genericParseJSON enumOptions

instance FromJSON Polarity where parseJSON = genericParseJSON enumOptions

instance ToJSON StatusChange where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON StarChange where
  toJSON = genericToJSON recordOptions
  toEncoding = genericToEncoding recordOptions

instance ToJSON NoteChange where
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
shelfNames = [(WholeLibrary, "library"), (ReadingList, "reading-list"), (ReadPapers, "read"), (StarredPapers, "starred")]

instance FromHttpApiData LibraryShelf where
  parseQueryParam t = maybe (Left ("unknown shelf " <> t)) Right (lookup t [(n, s) | (s, n) <- shelfNames])

instance ToHttpApiData LibraryShelf where
  toQueryParam s = fromMaybe "library" (lookup s shelfNames)

instance ToParamSchema LibraryShelf where
  toParamSchema _ = enumSchema (map snd shelfNames)
