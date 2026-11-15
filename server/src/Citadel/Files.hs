-- A stored file never changes, so replacing a paper's PDF stores a new one.
module Citadel.Files (FileType (..), hex, store, pathOf, StoredOnDisk (..), listStored, removeStored) where

import Control.Monad (filterM, forM)
import Crypto.Hash.SHA256 qualified as SHA256
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as LBS
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (decodeUtf8)
import Data.Time (UTCTime, getCurrentTime)
import System.Directory (createDirectoryIfMissing, doesDirectoryExist, doesFileExist, getModificationTime, listDirectory, removeFile, renameFile, setModificationTime)
import System.FilePath (takeExtension, takeFileName, (<.>), (</>))

data FileType = Pdf | Zip
  deriving stock (Bounded, Enum)

extension :: FileType -> String
extension = \case
  Pdf -> "pdf"
  Zip -> "zip"

-- Written under a temporary name and renamed, so a file is there whole or not at all. A file
-- stored again is dated anew, so the cleanup's grace period covers it until its row is saved.
store :: FilePath -> FileType -> LBS.ByteString -> IO Text
store dir fileType content = do
  let hash = hex (SHA256.hashlazy content)
      path = pathOf dir fileType hash
  exists <- doesFileExist path
  if exists
    then hash <$ (setModificationTime path =<< getCurrentTime)
    else do
      createDirectoryIfMissing True (dir </> Text.unpack (Text.take 2 hash))
      LBS.writeFile (path <.> "part") content
      renameFile (path <.> "part") path
      pure hash

hex :: BS.ByteString -> Text
hex = decodeUtf8 . BS.concatMap (\b -> BS.pack [digit (b `div` 16), digit (b `mod` 16)])
  where
    digit d = if d < 10 then 48 + d else 87 + d

pathOf :: FilePath -> FileType -> Text -> FilePath
pathOf dir fileType hash = dir </> Text.unpack (Text.take 2 hash) </> Text.unpack hash <.> extension fileType

data StoredOnDisk = StoredOnDisk
  { path :: FilePath,
    hash :: Maybe Text,
    writtenAt :: UTCTime
  }

listStored :: FilePath -> IO [StoredOnDisk]
listStored dir = do
  exists <- doesDirectoryExist dir
  shards <- if exists then filterM (doesDirectoryExist . (dir </>)) =<< listDirectory dir else pure []
  concat
    <$> forM
      shards
      ( \shard -> do
          names <- listDirectory (dir </> shard)
          forM
            names
            ( \name -> do
                let path = dir </> shard </> name
                writtenAt <- getModificationTime path
                pure StoredOnDisk {path, hash = if takeExtension name `elem` ['.' : extension t | t <- [minBound .. maxBound]] then Just (Text.pack (takeWhile (/= '.') (takeFileName name))) else Nothing, writtenAt}
            )
      )

removeStored :: StoredOnDisk -> IO ()
removeStored file = removeFile file.path
