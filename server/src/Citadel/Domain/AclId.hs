module Citadel.Domain.AclId (AclId, parseAclId, aclIdText) where

import Data.Char (isAsciiLower, isAsciiUpper, isDigit)
import Data.Text (Text)
import Data.Text qualified as Text

-- An ACL Anthology identifier, either the current scheme (2024.acl-long.1) or the
-- older one (P19-1001, W12-3903).
newtype AclId = AclId Text
  deriving stock (Eq, Ord, Show)

parseAclId :: Text -> Maybe AclId
parseAclId raw
  | not (Text.null t) && Text.all allowed t && Text.any isDigit t = Just (AclId t)
  | otherwise = Nothing
  where
    t = Text.strip raw
    allowed c = isAsciiLower c || isAsciiUpper c || isDigit c || c == '.' || c == '-'

aclIdText :: AclId -> Text
aclIdText (AclId t) = t
