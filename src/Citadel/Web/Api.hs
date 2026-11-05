module Citadel.Web.Api (Api, Routes (..), StatusForm (..), StarForm (..), NoteForm (..), ImportForm (..), GroupForm (..), RenameForm (..), MoveForm (..), MembershipForm (..), TopicForm (..), SeedForm (..), SeedTopicForm (..), WeightsForm (..), VenueForm (..), TierForm (..), MergeForm (..), UnmergeForm (..)) where

import Citadel.Web.Html (HTML, PDF)
import Citadel.Web.Json (JsonApi)
import Data.ByteString.Lazy qualified as LBS
import Data.Int (Int64)
import Data.Text (Text)
import GHC.Generics (Generic)
import Lucid (Html)
import Servant.API
import Web.FormUrlEncoded (FromForm)

-- The auth proxy (Authentik forward auth) signs users in and passes who they are along.
type Api = Header "X-authentik-uid" Text :> Header "X-authentik-username" Text :> NamedRoutes Routes

data Routes mode = Routes
  { api :: mode :- JsonApi,
    -- The client app: its files, and index.html for any other path, routed in the browser.
    app :: mode :- "app" :> Raw,
    papers ::
      mode
        :- QueryString :> Get '[HTML] (Html ()),
    library :: mode :- "library" :> ShelfList,
    readingList :: mode :- "library" :> "reading-list" :> ShelfList,
    readPapers :: mode :- "library" :> "read" :> ShelfList,
    starred :: mode :- "library" :> "starred" :> ShelfList,
    createGroup :: mode :- "library" :> "groups" :> ReqBody '[FormUrlEncoded] GroupForm :> Post '[HTML] (Html ()),
    renameGroup :: mode :- "library" :> "groups" :> Capture "groupId" Int64 :> ReqBody '[FormUrlEncoded] RenameForm :> Post '[HTML] (Html ()),
    moveGroup :: mode :- "library" :> "groups" :> Capture "groupId" Int64 :> "move" :> ReqBody '[FormUrlEncoded] MoveForm :> Post '[HTML] (Html ()),
    deleteGroup :: mode :- "library" :> "groups" :> Capture "groupId" Int64 :> Delete '[HTML] (Html ()),
    topics :: mode :- "topics" :> Get '[HTML] (Html ()),
    createTopic :: mode :- "topics" :> ReqBody '[FormUrlEncoded] TopicForm :> Post '[HTML] (Html ()),
    addSeed :: mode :- "topics" :> Capture "topicId" Int64 :> "seeds" :> ReqBody '[FormUrlEncoded] SeedForm :> Post '[HTML] (Html ()),
    removeSeed :: mode :- "topics" :> Capture "topicId" Int64 :> "seeds" :> Capture "paperId" Int64 :> Delete '[HTML] (Html ()),
    more :: mode :- "topics" :> Capture "topicId" Int64 :> "papers" :> Capture "paperId" Int64 :> "more" :> Post '[HTML] (Html ()),
    less :: mode :- "topics" :> Capture "topicId" Int64 :> "papers" :> Capture "paperId" Int64 :> "less" :> Post '[HTML] (Html ()),
    clearSeed :: mode :- "topics" :> Capture "topicId" Int64 :> "papers" :> Capture "paperId" Int64 :> "seed" :> Delete '[HTML] (Html ()),
    seedPaper :: mode :- "papers" :> Capture "paperId" Int64 :> "seed" :> ReqBody '[FormUrlEncoded] SeedTopicForm :> Post '[HTML] (Html ()),
    setStatus :: mode :- "papers" :> Capture "paperId" Int64 :> "status" :> ReqBody '[FormUrlEncoded] StatusForm :> Post '[HTML] (Html ()),
    setStar :: mode :- "papers" :> Capture "paperId" Int64 :> "star" :> ReqBody '[FormUrlEncoded] StarForm :> Post '[HTML] (Html ()),
    -- Served under its name, e.g. "<key> - <title>.pdf".
    paperPdf :: mode :- "papers" :> Capture "paperId" Int64 :> "pdf" :> Get '[PDF] (Headers '[Header "Content-Disposition" Text] LBS.ByteString),
    importPdf :: mode :- "papers" :> Capture "paperId" Int64 :> "pdf" :> "import" :> Post '[HTML] (Html ()),
    uploadPdf :: mode :- "papers" :> Capture "paperId" Int64 :> "pdf" :> ReqBody '[PDF, OctetStream] LBS.ByteString :> Put '[HTML] (Html ()),
    removePdf :: mode :- "papers" :> Capture "paperId" Int64 :> "pdf" :> Delete '[HTML] (Html ()),
    paperBibtex :: mode :- "papers" :> Capture "paperId" Int64 :> "bibtex" :> Get '[PlainText] Text,
    importBibtex :: mode :- "library" :> "import" :> ReqBody '[FormUrlEncoded] ImportForm :> Post '[PlainText] Text,
    -- `shelf` picks the library tab; the other parameters are the list's filters.
    exportBibtex :: mode :- "library" :> "export.bib" :> QueryString :> Get '[PlainText] Text,
    setMembership :: mode :- "papers" :> Capture "paperId" Int64 :> "groups" :> ReqBody '[FormUrlEncoded] MembershipForm :> Post '[HTML] (Html ()),
    saveNote :: mode :- "papers" :> Capture "paperId" Int64 :> "note" :> ReqBody '[FormUrlEncoded] NoteForm :> Post '[HTML] (Html ()),
    status :: mode :- "status" :> Get '[HTML] (Html ()),
    settings :: mode :- "settings" :> Get '[HTML] (Html ()),
    saveSettings :: mode :- "settings" :> ReqBody '[FormUrlEncoded] WeightsForm :> Post '[HTML] (Html ()),
    includeVenue :: mode :- "settings" :> "venues" :> "include" :> ReqBody '[FormUrlEncoded] VenueForm :> Post '[HTML] (Html ()),
    excludeVenue :: mode :- "settings" :> "venues" :> "exclude" :> ReqBody '[FormUrlEncoded] VenueForm :> Post '[HTML] (Html ()),
    addVenue :: mode :- "settings" :> "venues" :> "add" :> ReqBody '[FormUrlEncoded] VenueForm :> Post '[HTML] (Html ()),
    tiers :: mode :- "settings" :> "tiers" :> QueryParam "q" Text :> Get '[HTML] (Html ()),
    setTier :: mode :- "settings" :> "tiers" :> ReqBody '[FormUrlEncoded] TierForm :> Post '[HTML] (Html ()),
    mergeVenue :: mode :- "settings" :> "tiers" :> "merge" :> ReqBody '[FormUrlEncoded] MergeForm :> Post '[HTML] (Html ()),
    unmergeVenue :: mode :- "settings" :> "tiers" :> "unmerge" :> ReqBody '[FormUrlEncoded] UnmergeForm :> Post '[HTML] (Html ()),
    venueSuggestions :: mode :- "venue-suggestions" :> QueryString :> Get '[HTML] (Html ()),
    static :: mode :- "static" :> Raw
  }
  deriving stock (Generic)

type ShelfList = QueryString :> Get '[HTML] (Html ())

-- An empty status takes the paper off the reading list and the read papers.
newtype StatusForm = StatusForm {status :: Text}
  deriving stock (Generic)

instance FromForm StatusForm

newtype StarForm = StarForm {starred :: Bool}
  deriving stock (Generic)

instance FromForm StarForm

newtype NoteForm = NoteForm {note :: Text}
  deriving stock (Generic)

instance FromForm NoteForm

-- `group` is the group open when importing, empty for none.
data ImportForm = ImportForm {bibtex :: Text, group :: Text}
  deriving stock (Generic)

instance FromForm ImportForm

-- An empty parent puts the group at the top.
data GroupForm = GroupForm {name :: Text, parent :: Text}
  deriving stock (Generic)

instance FromForm GroupForm

newtype RenameForm = RenameForm {name :: Text}
  deriving stock (Generic)

instance FromForm RenameForm

-- Where a group was dropped: under which parent (empty for the top) and at which index.
data MoveForm = MoveForm {parent :: Text, position :: Int}
  deriving stock (Generic)

instance FromForm MoveForm

data MembershipForm = MembershipForm {group :: Int64, member :: Bool}
  deriving stock (Generic)

instance FromForm MembershipForm

newtype TopicForm = TopicForm {name :: Text}
  deriving stock (Generic)

instance FromForm TopicForm

newtype SeedForm = SeedForm {paper :: Text}
  deriving stock (Generic)

instance FromForm SeedForm

newtype SeedTopicForm = SeedTopicForm {topic :: Int64}
  deriving stock (Generic)

instance FromForm SeedTopicForm

data WeightsForm = WeightsForm {topic :: Double, recency :: Double, citations :: Double, authors :: Double, venue :: Double}
  deriving stock (Generic)

instance FromForm WeightsForm

newtype VenueForm = VenueForm {name :: Text}
  deriving stock (Generic)

instance FromForm VenueForm

-- An empty tier leaves the venue to the default rating.
data TierForm = TierForm {venue :: Text, tier :: Text}
  deriving stock (Generic)

instance FromForm TierForm

-- `q` is the tier table's filter, kept for the table shown afterwards.
data MergeForm = MergeForm {venue :: Text, target :: Text, q :: Maybe Text}
  deriving stock (Generic)

instance FromForm MergeForm

data UnmergeForm = UnmergeForm {source :: Text, sourceId :: Text, q :: Maybe Text}
  deriving stock (Generic)

instance FromForm UnmergeForm
