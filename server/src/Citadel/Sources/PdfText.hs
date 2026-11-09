-- The text of a PDF by poppler's pdftotext, pages separated by form feeds.
module Citadel.Sources.PdfText (extractText) where

import Citadel.Telemetry (traced)
import Data.ByteString qualified as BS
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (decodeUtf8Lenient)
import System.Exit (ExitCode (..))
import System.IO (hSetBinaryMode)
import System.Process (CreateProcess (..), StdStream (..), proc, waitForProcess, withCreateProcess)
import System.Timeout (timeout)

-- Nothing for a PDF without text, as a scan is, or one pdftotext can't read in a minute.
extractText :: FilePath -> IO (Maybe Text)
extractText path = traced "pdftotext" $ do
  result <- timeout 60_000_000 $
    withCreateProcess (proc "pdftotext" ["-enc", "UTF-8", path, "-"]) {std_out = CreatePipe, std_err = NoStream} $ \_ out _ process -> case out of
      Nothing -> pure Nothing
      Just handle -> do
        hSetBinaryMode handle True
        content <- BS.hGetContents handle
        code <- waitForProcess process
        pure (if code == ExitSuccess then Just content else Nothing)
  pure $ do
    -- PostgreSQL text can't hold NUL.
    text <- Text.filter (/= '\NUL') . decodeUtf8Lenient <$> (result >>= id)
    if Text.null (Text.strip (Text.filter (/= '\f') text)) then Nothing else Just text
