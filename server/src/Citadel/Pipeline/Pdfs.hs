module Citadel.Pipeline.Pdfs (importPdf, uploadPdf, removePdf, openPdf, paperText, extractTexts, cleanUpFiles) where

import Citadel.App (App, Env (..))
import Citadel.Db (runDb)
import Citadel.Db.FileTexts qualified as FileTexts
import Citadel.Db.Files (StoredFile (..))
import Citadel.Db.Files qualified as Files
import Citadel.Db.Library qualified as Library
import Citadel.Db.Papers qualified as Papers
import Citadel.Domain.BibTeX (CitedPaper (..))
import Citadel.Domain.Library (Entry)
import Citadel.Domain.Paper (PaperIds (..), StoredPaper (..))
import Citadel.Domain.Pdf (PdfSource (..), importFrom, looksLikePdf, maxPdfBytes, pdfFileName, sourceText)
import Citadel.Domain.User (UserId)
import Citadel.Files qualified
import Citadel.Pipeline.BibTeX (Key (..), currentKeys)
import Citadel.Sources.PdfText (extractText)
import Citadel.Sources.Pdfs (fetchPdf)
import Citadel.Telemetry (logError, logInfo, traced)
import Control.Monad (unless)
import Control.Monad.Reader (asks, liftIO)
import Data.ByteString qualified as BS
import Data.ByteString.Lazy qualified as LBS
import Data.Foldable (for_)
import Data.Int (Int64)
import Data.Maybe (fromMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (addUTCTime, getCurrentTime)
import System.Directory (doesFileExist)
import UnliftIO.Exception (displayException, tryAny)

-- From the first source that has it, the published version first. Answers the paper's
-- entry, which the PDF puts into the library.
importPdf :: UserId -> Int64 -> App (Either Text Entry)
importPdf user paperId = traced "import_pdf" $ do
  papers <- runDb (Papers.papersByIds [paperId])
  case [p.ids | p <- papers] of
    [] -> pure (Left "There is no such paper.")
    ids : _ -> case importFrom ids.aclId ids.arxivId of
      [] -> pure (Left "Neither the Anthology nor arXiv has this paper, so there is no PDF to import; upload one instead.")
      sources -> firstFound sources Nothing
  where
    firstFound [] problem = pure (Left (fromMaybe "No source had the PDF." problem))
    firstFound ((source, path) : rest) _ = do
      endpoint <- asks (if source == AnthologyPdf then envAnthology else envArxivPdf)
      liftIO (fetchPdf endpoint path) >>= \case
        Left problem -> firstFound rest (Just problem)
        Right (content, name) -> Right <$> keep user paperId source name content

uploadPdf :: UserId -> Int64 -> LBS.ByteString -> App (Either Text Entry)
uploadPdf user paperId content = traced "upload_pdf" $ do
  exists <- not . null <$> runDb (Papers.papersByIds [paperId])
  case problem of
    Just reason -> pure (Left reason)
    Nothing
      | not exists -> pure (Left "There is no such paper.")
      | otherwise -> Right <$> keep user paperId Upload Nothing content
  where
    problem
      | LBS.length content > fromIntegral maxPdfBytes = Just "The PDF is larger than 50 MB."
      | not (looksLikePdf content) = Just "That isn't a PDF."
      | otherwise = Nothing

keep :: UserId -> Int64 -> PdfSource -> Maybe Text -> LBS.ByteString -> App Entry
keep user paperId source detail content = do
  dir <- asks envPdfDir
  hash <- liftIO (Citadel.Files.store dir content)
  runDb (Files.savePdf user paperId StoredFile {sha256 = hash, size = LBS.length content, source = sourceText source} detail)
  runDb (Library.change user paperId id)

-- The paper may leave the library if nothing else keeps it there.
removePdf :: UserId -> Int64 -> App Entry
removePdf user paperId = traced "remove_pdf" $ do
  _ <- runDb (Files.removePdf user paperId)
  runDb (Library.change user paperId id)

-- The stored PDF and the name to give it; nothing if there is none, or its file is missing
-- (say, a backup restored without its files).
openPdf :: UserId -> Int64 -> App (Maybe (LBS.ByteString, Text))
openPdf user paperId = traced "open_pdf" $ do
  stored <- runDb (Files.currentPdf user paperId)
  keys <- currentKeys user [paperId]
  dir <- asks envPdfDir
  case (stored, keys) of
    (Just file, (_, key, paper) : _) -> do
      let path = Citadel.Files.pathOf dir file.sha256
      present <- liftIO (doesFileExist path)
      if present
        then Just . (,pdfFileName key.text paper.title) . LBS.fromStrict <$> liftIO (BS.readFile path)
        else pure Nothing
    _ -> pure Nothing

-- The text of the paper's PDF in the user's library, taken now if the worker hasn't yet.
paperText :: UserId -> Int64 -> App (Either Text Text)
paperText user paperId =
  traced "paper_text" $
    runDb (Files.currentPdf user paperId) >>= \case
      Nothing -> pure (Left "There is no PDF of this paper in the library.")
      Just file -> do
        text <- maybe (extracted file.sha256) pure =<< runDb (FileTexts.textOf file.sha256)
        pure (maybe (Left "The PDF has no text to take, as scans don't.") Right text)

-- The texts of stored PDFs, for searching them, a batch at a time.
extractTexts :: App ()
extractTexts = traced "extract_texts" $ do
  pending <- runDb (FileTexts.unextracted 20)
  for_ pending extracted
  unless (null pending) extractTexts

-- A text that can't be kept, such as one too large for its search index, counts as none, so
-- it doesn't hold up the files after it.
extracted :: Text -> App (Maybe Text)
extracted hash = do
  dir <- asks envPdfDir
  text <- liftIO (extractText (Citadel.Files.pathOf dir hash))
  tryAny (runDb (FileTexts.saveText hash text)) >>= \case
    Right () -> pure text
    Left e -> do
      logError ("The text of file " <> hash <> " can't be kept: " <> Text.pack (displayException e))
      Nothing <$ runDb (FileTexts.saveText hash Nothing)

-- Deletes stored files no PDF refers to any more, and ones left half-written. A file is
-- written before its row is saved, so only files older than an hour go, never one whose
-- row is about to be saved.
cleanUpFiles :: App ()
cleanUpFiles = traced "clean_up_files" $ do
  dir <- asks envPdfDir
  stored <- liftIO (Citadel.Files.listStored dir)
  referenced <- Set.fromList <$> runDb Files.referencedHashes
  cutoff <- addUTCTime (-3600) <$> liftIO getCurrentTime
  let unneeded = [f | f <- stored, f.writtenAt < cutoff, maybe True (`Set.notMember` referenced) f.hash]
  for_ unneeded (liftIO . Citadel.Files.removeStored)
  runDb FileTexts.forgetUnreferenced
  logInfo ("File cleanup: " <> Text.pack (show (length unneeded)) <> " of " <> Text.pack (show (length stored)) <> " stored files deleted")
