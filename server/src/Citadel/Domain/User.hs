module Citadel.Domain.User (UserId (..), User (..)) where

import Data.Int (Int64)
import Data.Text (Text)

newtype UserId = UserId Int64
  deriving stock (Eq, Show)

data User = User
  { userId :: UserId,
    name :: Text
  }
