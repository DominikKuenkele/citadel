module Citadel.Web.Api (Api, Routes (..)) where

import Citadel.Web.Json (JsonApi)
import Data.Text (Text)
import GHC.Generics (Generic)
import Servant.API

-- The auth proxy (Authentik forward auth) signs users in and passes who they are along.
type Api = Header "X-authentik-uid" Text :> Header "X-authentik-username" Text :> NamedRoutes Routes

data Routes mode = Routes
  { api :: mode :- JsonApi,
    -- The client app: its files, and index.html for any other path, routed in the browser.
    app :: mode :- Raw
  }
  deriving stock (Generic)
