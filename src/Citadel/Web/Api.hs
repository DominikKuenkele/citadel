module Citadel.Web.Api (Routes (..)) where

import Citadel.Web.Html (HTML)
import GHC.Generics (Generic)
import Lucid (Html)
import Servant.API

newtype Routes mode = Routes
  { home :: mode :- Get '[HTML] (Html ())
  }
  deriving stock (Generic)
