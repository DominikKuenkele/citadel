-- The Model Context Protocol, for assistants like Claude Code: JSON-RPC over HTTP, answered
-- as plain JSON, without sessions or streams. Its tools call the JSON API's handlers, so they
-- act as the signed-in user and keep the API's rules.
module Citadel.Web.Mcp (answer) where

import Citadel.App (App)
import Citadel.Domain.Library (Entry (..), ReadStatus (..))
import Citadel.Domain.Paper (StoredPaper (..), parsePaperRef)
import Citadel.Domain.Scoring (Direction, Matching, SortBy)
import Citadel.Domain.Topic (Polarity)
import Citadel.Domain.User (User (..), UserId)
import Citadel.Domain.Venue (Tier)
import Citadel.Pipeline.BibTeX qualified as Pipeline.BibTeX
import Citadel.Pipeline.Library qualified as Pipeline.Library
import Citadel.Pipeline.Papers qualified as Pipeline
import Citadel.Pipeline.Pdfs qualified as Pipeline.Pdfs
import Citadel.Telemetry (logError, traced)
import Citadel.Web.Json (JsonRoutes (..))
import Citadel.Web.Json qualified as Json
import Citadel.Web.Links (paperUrl, pdfUrl)
import Control.Monad (mfilter)
import Data.Aeson (FromJSON, Object, ToJSON (..), Value (..), object, withObject, (.!=), (.:), (.:?), (.=))
import Data.Aeson qualified as Aeson
import Data.Aeson.Key qualified as Key
import Data.Aeson.KeyMap qualified as KeyMap
import Data.Aeson.Types (Pair, Parser, parseEither)
import Data.ByteString.Lazy qualified as LBS
import Data.Functor ((<&>))
import Data.List (dropWhileEnd, find)
import Data.Maybe (fromMaybe)
import Data.Set qualified as Set
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Encoding (decodeUtf8Lenient)
import Servant (FromHttpApiData (..), ServerError (..), ToHttpApiData (..))
import Servant.Server.Generic (AsServerT)
import UnliftIO.Exception (displayException, fromException, tryAny)

-- Nothing for notifications and the client's responses, which get no answer.
answer :: App User -> JsonRoutes (AsServerT App) -> Value -> App (Maybe Value)
answer signedIn routes message = do
  -- Before anything else, so a wrong token fails the connection rather than a later call.
  User user _ <- signedIn
  case parseEither envelope message of
    Left _ -> pure (Just (failure Null (-32600) "Not a JSON-RPC message."))
    Right (Just Null, Just _, _) -> pure (Just (failure Null (-32600) "A request's id can't be null."))
    Right (Just requestId, Just method, params) -> Just <$> reply (tools user routes) requestId method params
    Right _ -> pure Nothing
  where
    -- An id that is present, even null, makes a request.
    envelope = withObject "message" $ \o -> (,,) (KeyMap.lookup "id" o) <$> o .:? "method" <*> o .:? "params" .!= mempty

reply :: [Tool] -> Value -> Text -> Object -> App Value
reply available requestId method params = case method of
  "initialize" -> pure (success (initialized params))
  "ping" -> pure (success (object []))
  "tools/list" -> pure (success (object ["tools" .= map describe available]))
  "tools/call" -> case parseEither (\o -> (,) <$> o .: "name" <*> o .:? "arguments" .!= mempty) params of
    Left problem -> pure (failure requestId (-32602) (Text.pack problem))
    Right (name, arguments) -> case find (\t -> t.name == name) available of
      Nothing -> pure (failure requestId (-32602) ("No tool " <> name))
      Just tool -> success <$> call tool arguments
  _ -> pure (failure requestId (-32601) ("No method " <> method))
  where
    success result = object ["jsonrpc" .= ("2.0" :: Text), "id" .= requestId, "result" .= result]

failure :: Value -> Int -> Text -> Value
failure requestId code message =
  object ["jsonrpc" .= ("2.0" :: Text), "id" .= requestId, "error" .= object ["code" .= code, "message" .= message]]

-- The client's version if it is one of ours; otherwise ours, and the client decides.
initialized :: Object -> Value
initialized params =
  object
    [ "protocolVersion" .= if requested `elem` map Just supported then requested else Just (last supported),
      "capabilities" .= object ["tools" .= object []],
      "serverInfo" .= object ["name" .= ("citadel" :: Text), "version" .= ("1" :: Text)],
      "instructions" .= instructions
    ]
  where
    requested = either (const Nothing) id (parseEither (.:? "protocolVersion") params) :: Maybe Text
    supported = ["2025-03-26", "2025-06-18", "2025-11-25"]

instructions :: Text
instructions =
  Text.unwords
    [ "Citadel keeps computational linguistics papers (arXiv cs.CL, the ACL Anthology, chosen venues)",
      "and ranks them for the signed-in user. A paper's score is the weighted mean of factors in [0, 1]:",
      "topicFit (only when ranking by a topic: closeness to its positive seeds, less to its negative ones),",
      "recency, citations, authorReputation (h-indexes) and venueTier. Only the ratio of the weights matters.",
      "Weights, topics and the library are the user's own; venue tiers and harvested venues are shared",
      "by all users."
    ]

data Tool = Tool
  { name :: Text,
    description :: Text,
    effect :: Effect,
    params :: [Param],
    run :: Object -> Parser (App Value)
  }

-- Clients may ask before a call that changes something, and more so before one that can
-- overwrite or remove.
data Effect = Reads | Adds | Changes
  deriving stock (Eq)

data Param = Param {name :: Text, required :: Bool, schema :: [Pair]}

describe :: Tool -> Value
describe tool =
  object
    [ "name" .= tool.name,
      "description" .= tool.description,
      "inputSchema"
        .= object
          [ "type" .= ("object" :: Text),
            "properties" .= object [Key.fromText p.name .= object p.schema | p <- tool.params],
            "required" .= [p.name | p <- tool.params, p.required]
          ],
      "annotations" .= object ["readOnlyHint" .= (tool.effect == Reads), "destructiveHint" .= (tool.effect == Changes)]
    ]

-- Refusals the API answers with, like an unknown topic, reach the assistant as the API's
-- outcome; bad arguments and errors as a failed call it can read.
call :: Tool -> Object -> App Value
call tool arguments = case parseEither tool.run arguments of
  Left problem -> pure (result True (Text.pack problem))
  Right action ->
    traced ("mcp " <> tool.name) (tryAny action) >>= \case
      Left e
        | Just serverError <- fromException @ServerError e -> pure (result True (refusal serverError))
        | otherwise -> do
            logError ("MCP tool " <> tool.name <> " failed: " <> Text.pack (displayException e))
            pure (result True "Citadel failed at this; the error is in its log.")
      Right (String text) -> pure (result False text)
      Right value -> pure (result False (decodeUtf8Lenient (LBS.toStrict (Aeson.encode value))))
  where
    result :: Bool -> Text -> Value
    result isError text = object ["content" .= [object ["type" .= ("text" :: Text), "text" .= text]], "isError" .= isError]
    refusal e = Text.pack (show e.errHTTPCode) <> " " <> Text.pack e.errReasonPhrase <> if LBS.null e.errBody then "" else ": " <> decodeUtf8Lenient (LBS.toStrict e.errBody)

tools :: UserId -> JsonRoutes (AsServerT App) -> [Tool]
tools user JsonRoutes {papers = listPapers, topics, groups, weights, setWeights, tiers, setTier, mergeVenue, unmergeVenue, harvestedVenues, addVenue, includeVenue, excludeVenue, status, setStatus, setStar, joinGroup, leaveGroup, createTopic, addSeed, setSeed, clearSeed, importBibtex, createGroup, renameGroup, moveGroup, deleteGroup, importPdf} =
  [ Tool
      { name = "search_papers",
        description = "Ranks papers like Citadel's paper list, 20 a page, best first. Without a shelf it lists all stored papers. Each row has the total score and each factor's value; sorting by `text` orders search results by how well they match.",
        effect = Reads,
        params =
          [ optional "query" "string" "What to search for: by default words that must all occur in the title or abstract, as word prefixes.",
            choice False "match" (httpNames [minBound .. maxBound :: Matching]) "How the query finds papers: words (the default); meaning, the 200 papers closest to it by SPECTER2 vectors among those the other filters let through, best for a described idea; or fulltext, words in the PDFs of the user's library.",
            optional "topicId" "integer" "Rank by fit to this topic (list_topics).",
            optional "minFit" "number" "With a topic: only papers that fit it at least this well (cosine similarity, about 0.8 to 0.95).",
            optional "days" "integer" "Only papers published in the last that many days.",
            optional "from" "string" "Only papers published on or after this day, YYYY-MM-DD.",
            optional "to" "string" "Only papers published on or before this day, YYYY-MM-DD.",
            optional "venue" "string" "Only papers at this venue: a row's venueKey, or its venue where it has none, as list_tiers names it.",
            optional "groupId" "integer" "Only papers in this library group or its subgroups (list_groups).",
            choice False "sort" (httpNames [minBound .. maxBound :: SortBy]) "What to sort by; total by default.",
            choice False "direction" (httpNames [minBound .. maxBound :: Direction]) "desc by default.",
            optional "page" "integer" "From 1.",
            choice False "shelf" (httpNames [minBound .. maxBound :: Json.LibraryShelf]) "Only papers in the user's library, on the reading list or read.",
            optional "starred" "boolean" "Only starred papers."
          ],
        run = \o -> do
          query <- o .:? "query"
          match <- traverse httpValue =<< o .:? "match"
          topic <- o .:? "topicId"
          minFit <- o .:? "minFit"
          days <- o .:? "days"
          from <- o .:? "from"
          to <- o .:? "to"
          venue <- o .:? "venue"
          group <- o .:? "groupId"
          sort <- traverse httpValue =<< o .:? "sort"
          direction <- traverse httpValue =<< o .:? "direction"
          page <- o .:? "page"
          shelf <- traverse httpValue =<< o .:? "shelf"
          starred <- o .:? "starred" .!= False
          pure $ do
            found <- listPapers query match days from to topic minFit venue group sort direction page shelf starred
            pure (fields ["total" .= found.total, "page" .= page, "papers" .= map paperRow found.papers])
      },
    Tool
      { name = "get_papers",
        description = "Up to 20 papers in full: all authors, abstract, comment, links to the paper and its PDF.",
        effect = Reads,
        params = [paperIds],
        run = \o -> do
          ids <- o .: "paperIds"
          pure (toJSON . map paperDetails <$> Pipeline.paperDetails user (take 20 ids))
      },
    Tool
      { name = "similar_papers",
        description = "The stored papers closest to a paper by their SPECTER2 vectors (title and abstract), closest first, with their cosine similarity. Empty while the paper has no vector.",
        effect = Reads,
        params = [paperId, optional "limit" "integer" "How many, 10 by default, at most 50."],
        run = \o -> do
          paper <- o .: "paperId"
          limit <- o .:? "limit" .!= 10
          pure $ do
            similar <- Pipeline.similarPapers user paper (max 1 (min 50 limit))
            pure (toJSON [fields ["id" .= p.paperId, "title" .= p.title, "published" .= p.publishedOn, "venue" .= p.venue, "similarity" .= rounded similarity] | (similarity, p) <- similar])
      },
    Tool
      { name = "read_paper",
        description = "The text of a paper's PDF in the user's library, by pages, as pdftotext takes it: tables and formulas come out rough. If the library has no PDF of it, fetch_pdf stores one from the Anthology or arXiv.",
        effect = Reads,
        params = [paperId, optional "fromPage" "integer" "1 by default.", optional "pages" "integer" "How many, 10 by default, at most 30."],
        run = \o -> do
          paper <- o .: "paperId"
          from <- max 1 <$> o .:? "fromPage" .!= 1
          count <- max 1 . min 30 <$> o .:? "pages" .!= 10
          pure $
            Pipeline.Pdfs.paperText user paper <&> \case
              Left reason -> String reason
              Right text ->
                let pages = dropWhileEnd (Text.null . Text.strip) (Text.splitOn "\f" text)
                    shown = take count (drop (from - 1) (zip [1 :: Int ..] pages))
                    heading
                      | null shown = "The paper has only " <> showText (length pages) <> " pages."
                      | otherwise = "Pages " <> showText from <> " to " <> showText (from - 1 + length shown) <> " of " <> showText (length pages) <> "."
                 in String (Text.intercalate "\n\n" (heading : ["[page " <> showText n <> "]\n" <> Text.strip page | (n, page) <- shown]))
      },
    Tool
      { name = "get_bibtex",
        description = "BibTeX entries of those of up to 100 papers that are in the user's library. A paper without a citation key gets one, which it keeps, as in an export.",
        effect = Adds,
        params = [paperIds],
        run = \o -> do
          ids <- o .: "paperIds"
          pure (toJSON . Text.intercalate "\n\n" <$> Pipeline.BibTeX.bibtexFor user (take 100 ids))
      },
    reading "list_topics" "The user's topics with their seed papers. A topic ranks papers by how close they are to its positive seeds and how far from its negative ones." (toJSON <$> topics),
    reading "list_groups" "The groups of the user's library, as a tree in order, with their numbers of papers." (toJSON <$> groups),
    reading "get_weights" "The user's weights of the score's factors." (toJSON <$> weights),
    reading "list_venues" "The venues whose papers are harvested from Semantic Scholar besides arXiv and the Anthology, and those excluded from it." (toJSON <$> harvestedVenues),
    reading "get_status" "How many papers Citadel has, how far embedding and the lookups at Semantic Scholar and OpenAlex have got, and when each background worker last ran." (toJSON <$> status),
    Tool
      { name = "list_tiers",
        description = "Venues as they are rated: rated ones first, then those with the most papers, 40 at most. `tier` is the venue's own rating, `defaultTier` what it counts as without one; `aliases` are the names Semantic Scholar and OpenAlex give it. tierScores are what each tier is worth in the score.",
        effect = Reads,
        params = [optional "query" "string" "Only venues whose key or proceedings title contains this."],
        run = \o -> do
          query <- o .:? "query"
          pure (tierTable <$> tiers query)
      },
    Tool
      { name = "set_weights",
        description = "Changes the given weights of the score's factors and keeps the others; 0 turns a factor off. Answers with all weights.",
        effect = Changes,
        params = [optional factor "number" "" | factor <- ["topic", "recency", "citations", "authors", "venue"]],
        run = \o -> do
          topic <- o .:? "topic"
          recency <- o .:? "recency"
          citations <- o .:? "citations"
          authors <- o .:? "authors"
          venue <- o .:? "venue"
          pure $ do
            current <- weights
            let or' = flip fromMaybe
            toJSON
              <$> setWeights
                Json.RankingWeights
                  { topic = topic `or'` current.topic,
                    recency = recency `or'` current.recency,
                    citations = citations `or'` current.citations,
                    authors = authors `or'` current.authors,
                    venue = venue `or'` current.venue
                  }
      },
    Tool
      { name = "set_tier",
        description = "Rates a venue for all users. Without a tier, the venue counts as its default again.",
        effect = Changes,
        params = [needed "venue" "string" "The venue key, as list_tiers shows it.", choice False "tier" (jsonNames [minBound .. maxBound :: Tier]) "tier1 for the field's top venues."],
        run = \o -> do
          change <- request o
          pure (tierTable <$> setTier (Just change.venue) change)
      },
    Tool
      { name = "merge_venue",
        description = "Marks a venue outside the Anthology the same as another, an Anthology venue or a rated one, for when the sources name one venue differently. Its papers then count as the target's.",
        effect = Changes,
        params = [needed "venue" "string" "The venue key to merge.", needed "target" "string" "The venue key it is the same as."],
        run = \o -> do
          merge <- request o
          pure (tierTable <$> mergeVenue (Just merge.target) merge)
      },
    Tool
      { name = "unmerge_venue",
        description = "Takes back a manual merge, by the alias that list_tiers shows for the target.",
        effect = Changes,
        params = [choice True "source" (jsonNames [minBound .. maxBound :: Json.VenueSource]) "", needed "sourceId" "string" "The alias's sourceId."],
        run = \o -> do
          unmerge <- request o
          pure (tierTable <$> unmergeVenue Nothing unmerge)
      },
    venueChange "add_venue" "Starts harvesting a venue from Semantic Scholar, by its name there, all years once and then each day." Adds addVenue,
    venueChange "include_venue" "Harvests a venue that is known but excluded again." Adds includeVenue,
    venueChange "exclude_venue" "Stops harvesting a venue; its papers stay." Changes excludeVenue,
    Tool
      { name = "set_status",
        description = "Puts a paper on the user's reading list (toRead) or among the read ones (haveRead), or takes it off both. A paper without status, star or group leaves the library.",
        effect = Changes,
        params = [paperId, choice False "status" (jsonNames [minBound .. maxBound :: ReadStatus]) "None takes it off both."],
        run = \o -> do
          paper <- o .: "paperId"
          change <- request o
          pure (toJSON <$> setStatus paper change)
      },
    Tool
      { name = "set_star",
        description = "Stars a paper in the user's library or takes its star.",
        effect = Changes,
        params = [paperId, needed "starred" "boolean" ""],
        run = \o -> do
          paper <- o .: "paperId"
          change <- request o
          pure (toJSON <$> setStar paper change)
      },
    Tool
      { name = "set_group",
        description = "Puts a paper in a group of the user's library or takes it out.",
        effect = Changes,
        params = [paperId, needed "groupId" "integer" "", needed "member" "boolean" ""],
        run = \o -> do
          paper <- o .: "paperId"
          group <- o .: "groupId"
          member <- o .: "member"
          pure (toJSON <$> (if member then joinGroup else leaveGroup) paper group)
      },
    Tool
      { name = "add_to_library",
        description = "Puts a paper on the user's reading list or among the read ones, by its arXiv or ACL Anthology id or link, importing it from arXiv if Citadel doesn't have it yet. Answers its paperId.",
        effect = Adds,
        params =
          [ needed "paper" "string" "E.g. 2401.01234, 2024.acl-long.1 or a link to either.",
            choice False "status" (jsonNames [minBound .. maxBound :: ReadStatus]) "toRead by default.",
            optional "groupId" "integer" "A group to put it in as well (list_groups)."
          ],
        run = \o -> do
          ref <- maybe (fail "Not an arXiv or ACL Anthology id or link.") pure . parsePaperRef =<< o .: "paper"
          wanted <- o .:? "status" .!= ToRead
          group <- o .:? "groupId"
          pure $
            Pipeline.Library.addPaper user ref wanted group <&> \case
              Left reason -> String reason
              Right (paper, entry) -> fields ["paperId" .= paper, "status" .= entry.status, "starred" .= entry.starred, "groups" .= Set.toList entry.groups]
      },
    Tool
      { name = "import_bibtex",
        description = "Imports BibTeX entries into the user's library: entries with an arXiv id, ACL Anthology id or DOI are matched to Citadel's papers or fetched, the others kept as they are.",
        effect = Adds,
        params = [needed "bibtex" "string" "", optional "group" "integer" "The group to put the papers in."],
        run = \o -> do
          imported <- request o
          pure (toJSON <$> importBibtex imported)
      },
    Tool
      { name = "fetch_pdf",
        description = "Stores a paper's PDF in the user's library, from the Anthology or arXiv, which also puts the paper in the library.",
        effect = Adds,
        params = [paperId],
        run = \o -> do
          paper <- o .: "paperId"
          pure (toJSON <$> importPdf paper)
      },
    Tool
      { name = "create_group",
        description = "Creates a group in the user's library, at the top or under another group. Answers all groups.",
        effect = Adds,
        params = [needed "name" "string" "", optional "parent" "integer" "The groupId to create it under."],
        run = \o -> do
          new <- request o
          pure (toJSON <$> createGroup new)
      },
    Tool
      { name = "rename_group",
        description = "Renames a group of the user's library.",
        effect = Changes,
        params = [needed "groupId" "integer" "", needed "name" "string" ""],
        run = \o -> do
          group <- o .: "groupId"
          name <- request o
          pure (toJSON <$> renameGroup group name)
      },
    Tool
      { name = "move_group",
        description = "Moves a group under another one, or to the top without a parent, at a position among its new siblings.",
        effect = Changes,
        params = [needed "groupId" "integer" "", optional "parent" "integer" "", needed "position" "integer" "From 0."],
        run = \o -> do
          group <- o .: "groupId"
          place <- request o
          pure (toJSON <$> moveGroup group place)
      },
    Tool
      { name = "delete_group",
        description = "Deletes a group and its subgroups. Their papers stay in the library if anything else keeps them there.",
        effect = Changes,
        params = [needed "groupId" "integer" ""],
        run = \o -> do
          group <- o .: "groupId"
          pure (toJSON <$> deleteGroup group)
      },
    Tool
      { name = "create_topic",
        description = "Creates a topic, which ranks papers once it has seeds.",
        effect = Adds,
        params = [needed "name" "string" ""],
        run = \o -> do
          new <- request o
          pure (toJSON <$> createTopic new)
      },
    Tool
      { name = "add_seed",
        description = "Adds a paper as a positive seed of a topic by its arXiv or ACL Anthology id or link, importing it from arXiv if Citadel doesn't have it yet.",
        effect = Adds,
        params = [topicId, needed "paper" "string" "E.g. 2401.01234 or 2024.acl-long.1."],
        run = \o -> do
          topic <- o .: "topicId"
          new <- request o
          pure (toJSON <$> addSeed topic new)
      },
    Tool
      { name = "set_seed",
        description = "Makes a stored paper a positive or negative seed of a topic. The topic ranks by it right away if the paper has a vector.",
        effect = Changes,
        params = [topicId, paperId, choice True "polarity" (jsonNames [minBound .. maxBound :: Polarity]) ""],
        run = \o -> do
          topic <- o .: "topicId"
          paper <- o .: "paperId"
          change <- request o
          pure (toJSON <$> setSeed topic paper change)
      },
    Tool
      { name = "clear_seed",
        description = "Removes a paper from a topic's seeds.",
        effect = Changes,
        params = [topicId, paperId],
        run = \o -> do
          topic <- o .: "topicId"
          paper <- o .: "paperId"
          pure (toJSON <$> clearSeed topic paper)
      }
  ]
  where
    reading name description action = Tool {name, description, effect = Reads, params = [], run = const (pure action)}
    venueChange name description effect change =
      Tool
        { name,
          description,
          effect,
          params = [needed "name" "string" ""],
          run = \o -> do
            venue <- request o
            pure (toJSON <$> change venue)
        }
    paperId = needed "paperId" "integer" ""
    topicId = needed "topicId" "integer" ""
    paperIds = Param {name = "paperIds", required = True, schema = ["type" .= ("array" :: Text), "items" .= object ["type" .= ("integer" :: Text)]]}

-- The arguments as the API's request body.
request :: (FromJSON a) => Object -> Parser a
request = Aeson.parseJSON . Object

httpValue :: (FromHttpApiData a) => Text -> Parser a
httpValue = either (fail . Text.unpack) pure . parseQueryParam

needed, optional :: Text -> Text -> Text -> Param
needed name kind about = (optional name kind about) {required = True}
optional name kind about = Param {name, required = False, schema = ("type" .= kind) : ["description" .= about | not (Text.null about)]}

choice :: Bool -> Text -> [Text] -> Text -> Param
choice required name values about = Param {name, required, schema = ["type" .= ("string" :: Text), "enum" .= values] <> ["description" .= about | not (Text.null about)]}

-- What ranking shows of a paper, short, since an assistant reads many.
paperRow :: Json.PaperItem -> Value
paperRow p =
  fields
    [ "id" .= p.paperId,
      "title" .= p.title,
      "authors" .= shortened p.authors,
      "published" .= p.publishedOn,
      "venue" .= p.venue,
      "venueKey" .= mfilter ((/= p.venue) . Just) p.venueKey,
      "tier" .= p.tier,
      "citations" .= p.citationCount,
      "score" .= rounded p.score.total,
      "factors" .= object [Key.fromText (enumText c.factor) .= rounded c.value | c <- p.score.components],
      "textMatch" .= fmap rounded p.score.textMatch,
      "library" .= p.entry,
      "seed" .= p.seed
    ]
  where
    shortened authors = case splitAt 3 authors of
      (shown, []) -> shown
      (shown, rest) -> shown <> ["and " <> Text.pack (show (length rest)) <> " more"]

paperDetails :: StoredPaper -> Value
paperDetails p =
  fields
    [ "id" .= p.paperId,
      "title" .= p.title,
      "authors" .= p.authors,
      "abstract" .= p.abstract,
      "comment" .= p.comment,
      "venue" .= p.venue,
      "published" .= p.publishedOn,
      "citations" .= p.citationCount,
      "link" .= paperUrl p.ids,
      "pdf" .= pdfUrl p.ids
    ]

-- The tier table without what only the settings page needs.
tierTable :: Json.TierTable -> Value
tierTable t = fields ["tiers" .= t.tiers, "tierScores" .= t.tierScores, "notice" .= t.notice]

-- Without nulls and empty lists, which cost the reader without telling anything.
fields :: [Pair] -> Value
fields = object . filter (\(_, v) -> v /= Null && v /= Array mempty)

rounded :: Double -> Double
rounded x = fromIntegral (round (x * 100) :: Integer) / 100

-- The values as the API takes them, so a new one reaches the tools by itself.
jsonNames :: (ToJSON a) => [a] -> [Text]
jsonNames = map enumText

httpNames :: (ToHttpApiData a) => [a] -> [Text]
httpNames = map toQueryParam

showText :: (Show a) => a -> Text
showText = Text.pack . show

enumText :: (ToJSON a) => a -> Text
enumText a = case toJSON a of
  String t -> t
  other -> Text.pack (show other)
