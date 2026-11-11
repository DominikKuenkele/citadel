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
    mcp :: mode :- "api" :> "mcp" :> ReqBody '[JSON] Value :> UVerb 'POST '[JSON] '[WithStatus 200 Value, WithStatus 202 NoContent],
    -- Raw, as a typed route doesn't match a request for a stream, which then reached the
    -- client app.
    mcpEvents :: mode :- "api" :> "mcp" :> Raw,
    app :: mode :- Raw
  }
  deriving stock (Generic)
