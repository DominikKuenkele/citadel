module Citadel.Sources.Arxiv
  ( Announcement (..),
    fetchAnnouncements,
    fetchPapers,
    parseFeed,
    parseEntries,
  )
where

import Citadel.Domain.ArxivId (ArxivId, arxivIdText, parseArxivId)
import Citadel.Domain.Paper (ArxivPaper (..))
import Citadel.Sources.Http (send)
import Citadel.Telemetry (traced)
import Control.Exception (displayException, throwIO)
import Data.Bifunctor (first)
import Data.ByteString.Lazy qualified as LBS
import Data.Maybe (listToMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (Day, UTCTime (..), ZonedTime (..), localDay)
import Data.Time.Format.ISO8601 (iso8601ParseM)
import Network.HTTP.Client (Manager, parseRequest)
import Text.XML qualified as XML
import Text.XML.Cursor (Cursor, content, element, fromDocument, ($/), ($//), (&/))

data Announcement = Announcement
  { arxivId :: ArxivId,
    announcedOn :: Day
  }
  deriving stock (Eq, Show)

fetchAnnouncements :: Manager -> IO [Announcement]
fetchAnnouncements manager = traced "arxiv.fetch_announcements" $ do
  request <- parseRequest "https://rss.arxiv.org/atom/cs.CL"
  send manager request >>= either (throwIO . userError . Text.unpack) pure . parseFeed

fetchPapers :: Manager -> [ArxivId] -> IO [ArxivPaper]
fetchPapers _ [] = pure []
fetchPapers manager ids = traced "arxiv.fetch_papers" $ do
  request <-
    parseRequest . Text.unpack $
      "https://export.arxiv.org/api/query?id_list="
        <> Text.intercalate "," (map arxivIdText ids)
        <> "&max_results="
        <> Text.pack (show (length ids))
  send manager request >>= either (throwIO . userError . Text.unpack) pure . parseEntries

-- Replacements are new versions of papers announced earlier, so only first
-- announcements (including cross-lists from other categories) count as new.
parseFeed :: LBS.ByteString -> Either Text [Announcement]
parseFeed body = do
  cursor <- parseXml body
  traverse announcement (filter isNew (cursor $// element (atom "entry")))
  where
    isNew entry = field entry (arxiv "announce_type") `elem` [Just "new", Just "cross"]
    announcement entry = do
      oaiId <- required "id" (field entry (atom "id"))
      arxivId <- required "arXiv ID" (Text.stripPrefix "oai:arXiv.org:" oaiId >>= parseArxivId)
      published <- required "published" (field entry (atom "published"))
      announcedOn <- required "published" (localDay . zonedTimeToLocalTime <$> iso8601ParseM (Text.unpack published))
      pure Announcement {arxivId, announcedOn}

parseEntries :: LBS.ByteString -> Either Text [ArxivPaper]
parseEntries body = do
  cursor <- parseXml body
  traverse paper (cursor $// element (atom "entry"))
  where
    paper entry = do
      idUrl <- required "id" (field entry (atom "id"))
      arxivId <- required "arXiv ID" (parseArxivId (snd (Text.breakOnEnd "/abs/" idUrl)))
      title <- normalize <$> required "title" (field entry (atom "title"))
      abstract <- normalize <$> required "summary" (field entry (atom "summary"))
      published <- required "published" (field entry (atom "published"))
      publishedOn <- required "published" (utctDay <$> iso8601ParseM (Text.unpack published))
      pure
        ArxivPaper
          { arxivId,
            title,
            abstract,
            authors = map normalize (entry $/ element (atom "author") &/ element (atom "name") &/ content),
            comment = normalize <$> field entry (arxiv "comment"),
            publishedOn
          }
    normalize = Text.unwords . Text.words

parseXml :: LBS.ByteString -> Either Text Cursor
parseXml = fmap fromDocument . first (Text.pack . displayException) . XML.parseLBS XML.def

field :: Cursor -> XML.Name -> Maybe Text
field cursor name = listToMaybe [Text.concat (child $/ content) | child <- cursor $/ element name]

required :: Text -> Maybe a -> Either Text a
required what = maybe (Left ("missing or invalid " <> what)) Right

atom :: Text -> XML.Name
atom local = XML.Name local (Just "http://www.w3.org/2005/Atom") Nothing

arxiv :: Text -> XML.Name
arxiv local = XML.Name local (Just "http://arxiv.org/schemas/atom") Nothing
