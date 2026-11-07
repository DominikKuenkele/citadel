module Citadel.Domain.AppLogin (loginRedirect) where

import Data.Char (isDigit)
import Data.Text (Text)
import Data.Text qualified as Text

-- Where the browser takes a login's code. Only an app on this device can be the target: the
-- desktop app's listener on the loopback address or the Android apps' own links, so a link
-- from elsewhere can't send a code to another site.
loginRedirect :: Text -> Text -> Maybe Text
loginRedirect returnTo code
  | returnTo `elem` ["citadel://login", "citadel-dev://login"] || isLoopback = Just (returnTo <> "?code=" <> code)
  | otherwise = Nothing
  where
    isLoopback = case Text.stripPrefix "http://127.0.0.1:" returnTo >>= Text.stripSuffix "/callback" of
      Just port -> not (Text.null port) && Text.all isDigit port
      Nothing -> False
