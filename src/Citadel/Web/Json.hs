{-# LANGUAGE DeriveAnyClass #-}

-- The JSON API the client app uses. Its OpenAPI description, derived from these types, is what
-- the client's TypeScript types and Zod schemas are generated from (`task api`).
module Citadel.Web.Json (JsonRoutes (..), JsonApi, Me (..), openApi) where

import Data.Aeson (ToJSON)
import Data.OpenApi (Info (..), OpenApi (..), ToSchema)
import Data.Proxy (Proxy (..))
import Data.Text (Text)
import GHC.Generics (Generic)
import Servant.API
import Servant.OpenApi (toOpenApi)

type JsonApi = "api" :> NamedRoutes JsonRoutes

newtype JsonRoutes mode = JsonRoutes
  { me :: mode :- "me" :> Get '[JSON] Me
  }
  deriving stock (Generic)

-- Who is signed in.
newtype Me = Me {name :: Text}
  deriving stock (Eq, Show, Generic)
  deriving anyclass (ToJSON, ToSchema)

openApi :: OpenApi
openApi = (toOpenApi (Proxy @JsonApi)) {_openApiInfo = mempty {_infoTitle = "Citadel", _infoVersion = "1"}}
