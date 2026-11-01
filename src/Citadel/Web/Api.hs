module Citadel.Web.Api (Routes (..), TopicForm (..), SeedForm (..)) where

import Citadel.Web.Html (HTML)
import Data.Int (Int64)
import Data.Text (Text)
import Data.Time (Day)
import GHC.Generics (Generic)
import Lucid (Html)
import Servant.API
import Web.FormUrlEncoded (FromForm)

data Routes mode = Routes
  { digest :: mode :- QueryParam "from" Day :> QueryParam "to" Day :> Get '[HTML] (Html ()),
    topics :: mode :- "topics" :> Get '[HTML] (Html ()),
    createTopic :: mode :- "topics" :> ReqBody '[FormUrlEncoded] TopicForm :> Post '[HTML] (Html ()),
    addSeed :: mode :- "topics" :> Capture "topicId" Int64 :> "seeds" :> ReqBody '[FormUrlEncoded] SeedForm :> Post '[HTML] (Html ()),
    removeSeed :: mode :- "topics" :> Capture "topicId" Int64 :> "seeds" :> Capture "paperId" Int64 :> Delete '[HTML] (Html ()),
    save :: mode :- "topics" :> Capture "topicId" Int64 :> "papers" :> Capture "paperId" Int64 :> "save" :> Post '[HTML] (Html ()),
    dismiss :: mode :- "topics" :> Capture "topicId" Int64 :> "papers" :> Capture "paperId" Int64 :> "dismiss" :> Post '[HTML] (Html ()),
    saved :: mode :- "saved" :> Get '[HTML] (Html ())
  }
  deriving stock (Generic)

newtype TopicForm = TopicForm {name :: Text}
  deriving stock (Generic)

instance FromForm TopicForm

newtype SeedForm = SeedForm {arxivId :: Text}
  deriving stock (Generic)

instance FromForm SeedForm
