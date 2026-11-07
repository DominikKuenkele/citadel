module Citadel.Sources.Arxiv
  ( Page (..),
    harvest,
    fetchPaper,
    parsePage,
  )
where

import Citadel.Domain.ArxivId (ArxivId, arxivIdText, parseArxivId)
import Citadel.Domain.Latex (fromLatex)
import Citadel.Domain.Paper (ArxivPaper (..))
import Citadel.Sources.Http (Endpoint (..), send)
import Citadel.Telemetry (traced)
import Control.Concurrent (threadDelay)
import Control.Exception (displayException, throwIO)
import Control.Monad (unless)
import Control.Monad.IO.Class (liftIO)
import Data.Bifunctor (first)
import Data.ByteString.Lazy qualified as LBS
import Data.Foldable (for_)
import Data.Maybe (catMaybes, isNothing, listToMaybe, mapMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (decodeUtf8, encodeUtf8)
import Data.Time (Day)
import Data.Time.Format.ISO8601 (iso8601ParseM, iso8601Show)
import Network.HTTP.Client (parseRequest)
import Network.HTTP.Types.URI (urlEncode)
import Text.XML qualified as XML
import Text.XML.Cursor (Cursor, attribute, content, element, fromDocument, ($/), ($//), (&/))
import UnliftIO (MonadUnliftIO)

-- `changedUpTo` is the latest change date on the page; records arrive ordered by it,
-- so it shows how far a harvest has got (OAI-PMH doesn't report a total).
data Page = Page
  { papers :: [ArxivPaper],
    unreadable :: Int,
    changedUpTo :: Maybe Day,
    resumptionToken :: Maybe Text
  }
  deriving stock (Eq, Show)

-- OAI-PMH `from` filters on the last modification, not on submission: without it
-- the whole cs.CL set is harvested, with it everything changed since that day.
-- The handler returns whether to go on with the next page.
harvest :: (MonadUnliftIO m) => Endpoint -> Maybe Day -> (Page -> m Bool) -> m ()
harvest endpoint from handle = go ("verb=ListRecords&set=cs:cs:CL&metadataPrefix=arXiv" <> foldMap (("&from=" <>) . Text.pack . iso8601Show) from)
  where
    go query = do
      page <- liftIO (traced "arxiv.list_records" (request endpoint query))
      more <- handle page
      for_ (if more then page.resumptionToken else Nothing) $ \token -> do
        -- arXiv's terms of use ask for at most one request every three seconds.
        liftIO (threadDelay 3000000)
        go ("verb=ListRecords&resumptionToken=" <> decodeUtf8 (urlEncode True (encodeUtf8 token)))

fetchPaper :: Endpoint -> ArxivId -> IO (Maybe ArxivPaper)
fetchPaper endpoint arxivId = traced "arxiv.get_record" $ do
  page <- request endpoint ("verb=GetRecord&metadataPrefix=arXiv&identifier=oai:arXiv.org:" <> arxivIdText arxivId)
  pure (listToMaybe page.papers)

request :: Endpoint -> Text -> IO Page
request endpoint query = do
  req <- parseRequest (Text.unpack (endpoint.baseUrl <> "/oai?" <> query))
  send endpoint.manager req >>= either (throwIO . userError . Text.unpack) pure . parsePage

-- Records that can't be read are counted instead of failing the page, so one
-- malformed record doesn't block a harvest of the whole set.
parsePage :: LBS.ByteString -> Either Text Page
parsePage body = do
  cursor <- first (Text.pack . displayException) (fromDocument <$> XML.parseLBS XML.def body)
  for_ (listToMaybe (cursor $// element (oai "error"))) $ \err ->
    unless (attribute "code" err `elem` [["noRecordsMatch"], ["idDoesNotExist"]]) $
      Left ("OAI error " <> Text.concat (attribute "code" err) <> ": " <> Text.concat (err $/ content))
  let parsed = [paper r | r <- cursor $// element (oai "record"), not (deleted r)]
  pure
    Page
      { papers = catMaybes parsed,
        unreadable = length (filter isNothing parsed),
        changedUpTo = maximumMaybe (mapMaybe (iso8601ParseM . Text.unpack) (cursor $// element (oai "header") &/ element (oai "datestamp") &/ content)),
        resumptionToken = token cursor
      }
  where
    deleted record = ["deleted"] `elem` map (attribute "status") (record $/ element (oai "header"))
    maximumMaybe days = if null days then Nothing else Just (maximum days)
    token cursor = case [Text.concat (t $/ content) | t <- cursor $// element (oai "resumptionToken")] of
      t : _ | not (Text.null t) -> Just t
      _ -> Nothing

paper :: Cursor -> Maybe ArxivPaper
paper record = do
  metadata <- listToMaybe (record $// element (meta "arXiv"))
  arxivId <- parseArxivId =<< text metadata "id"
  -- arXiv titles carry LaTeX math like FAC$^2$E; abstracts keep it, as it is mostly real math.
  title <- fromLatex <$> text metadata "title"
  abstract <- normalize <$> text metadata "abstract"
  publishedOn <- iso8601ParseM . Text.unpack =<< text metadata "created"
  pure
    ArxivPaper
      { arxivId,
        title,
        abstract,
        authors = map authorName (metadata $/ element (meta "authors") &/ element (meta "author")),
        comment = normalize <$> text metadata "comments",
        publishedOn
      }
  where
    authorName author = Text.unwords (mapMaybe (text author) ["forenames", "keyname", "suffix"])

text :: Cursor -> Text -> Maybe Text
text cursor name = listToMaybe [Text.concat (c $/ content) | c <- cursor $/ element (meta name)]

normalize :: Text -> Text
normalize = Text.unwords . Text.words

oai :: Text -> XML.Name
oai local = XML.Name local (Just "http://www.openarchives.org/OAI/2.0/") Nothing

meta :: Text -> XML.Name
meta local = XML.Name local (Just "http://arxiv.org/OAI/arXiv/") Nothing
