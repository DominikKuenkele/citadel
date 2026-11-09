module Citadel.Pipeline.AppTokens (grantLogin, exchangeLogin, createToken, userForHeader, hashed) where

import Citadel.App (App)
import Citadel.Db (runDb)
import Citadel.Db.AppTokens (AppToken (..))
import Citadel.Db.AppTokens qualified as AppTokens
import Citadel.Domain.AppLogin (loginRedirect)
import Citadel.Domain.User (User, UserId)
import Citadel.Files (hex)
import Citadel.Telemetry (traced)
import Control.Monad.Reader (liftIO)
import Crypto.Hash.SHA256 qualified as SHA256
import Data.Foldable (for_)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (encodeUtf8)
import System.Entropy (getEntropy)

-- The user, signed in through the browser, lets an app on their device in. The answer is where
-- the browser takes the code; the app needs its own secret to turn the code into a token, so
-- whoever intercepts the code on its way gets nothing.
grantLogin :: UserId -> Text -> Text -> Text -> App (Either Text Text)
grantLogin user typedDevice challenge returnTo = traced "grant_app_login" $ do
  code <- randomText
  let device = Text.strip typedDevice
  case loginRedirect returnTo code of
    Nothing -> pure (Left "This sign-in link doesn't lead to a Citadel app.")
    Just redirect
      | Text.null device -> pure (Left "Name the device.")
      | Text.null challenge -> pure (Left "This sign-in link is incomplete; start again from the app.")
      | otherwise -> Right redirect <$ runDb (AppTokens.saveLogin (hashed code) user device challenge)

-- The device's token, which is only stored hashed. A code works once, right or wrong.
exchangeLogin :: Text -> Text -> App (Either Text Text)
exchangeLogin code verifier =
  traced "exchange_app_login" $
    runDb (AppTokens.takeLogin (hashed code)) >>= \case
      Just login | login.challenge == hashed verifier -> do
        token <- ("citadel_" <>) <$> randomText
        Right token <$ runDb (AppTokens.insert login.user login.device (hashed token))
      _ -> pure (Left "This sign-in has expired; start again.")

-- An assistant's, shown once and kept only hashed, like a device's. Under a name of its own,
-- so the list tells them apart.
createToken :: UserId -> Text -> App (Either Text Text)
createToken user typedName = traced "create_app_token" $ do
  let name = Text.strip typedName
  taken <- any (\t -> t.name == name) <$> runDb (AppTokens.list user)
  if Text.null name
    then pure (Left "Name the token.")
    else
      if taken
        then pure (Left ("A device or token is signed in as " <> name <> " already; choose another name."))
        else do
          token <- ("citadel_" <>) <$> randomText
          Right token <$ runDb (AppTokens.insertAssistant user name (hashed token))

-- From an Authorization header; Nothing for anything but a valid token.
userForHeader :: Text -> App (Maybe User)
userForHeader header = traced "check_app_token" $ case Text.stripPrefix "Bearer " header of
  Nothing -> pure Nothing
  Just token -> do
    let hash = hashed (Text.strip token)
    owner <- runDb (AppTokens.ownerOf hash)
    owner <$ for_ owner (const (runDb (AppTokens.seen hash)))

randomText :: App Text
randomText = hex <$> liftIO (getEntropy 32)

hashed :: Text -> Text
hashed = hex . SHA256.hash . encodeUtf8
