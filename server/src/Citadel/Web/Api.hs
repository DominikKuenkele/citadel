module Citadel.Web.Api (Api, Routes (..)) where

import Citadel.Web.Json (JsonApi)
import Data.Aeson (Value)
import Data.Text (Text)
import GHC.Generics (Generic)
import Servant.API

-- The auth proxy (Authentik forward auth) signs users in and passes who they are along.
-- The apps can't use it and send a token instead.
type Api = Header "X-authentik-uid" Text :> Header "X-authentik-username" Text :> Header "Authorization" Text :> NamedRoutes Routes

data Routes mode = Routes
  { api :: mode :- JsonApi,
    -- The Model Context Protocol (Citadel.Web.Mcp), outside the JSON API's description.
    mcp :: mode :- "api" :> "mcp" :> ReqBody '[JSON] Value :> UVerb 'POST '[JSON] '[WithStatus 200 Value, WithStatus 202 NoContent],
    -- Where a client would listen for messages from the server, which sends none.
    mcpEvents :: mode :- "api" :> "mcp" :> Get '[JSON] NoContent,
    -- The client app: its files, and index.html for any other path, routed in the browser.
    app :: mode :- Raw
  }
  deriving stock (Generic)
