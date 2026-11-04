module Citadel.Web.Pages.Status (statusPage) where

import Citadel.Db.Papers (Progress (..), Readiness (..), Stats (..))
import Citadel.Db.Runs (Run (..))
import Citadel.Db.Venues (VenueRow (..))
import Citadel.Web.Html (Tab (..), cardClass, layout, mutedClass, pageHeader, sectionLabel)
import Data.Foldable (for_)
import Data.Int (Int64)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (Day, UTCTime, defaultTimeLocale, formatTime)
import Lucid hiding (for_)

statusPage :: Text -> Maybe Int -> Maybe Text -> Stats -> [Run] -> [VenueRow] -> Html ()
statusPage viewer importLimit model stats runs venues = layout viewer StatusTab "Status" $
  section_ [class_ "space-y-4"] $ do
    pageHeader "Status" "What the background work last did, and how far the papers are embedded and enriched."
    div_ [class_ cardClass] $ do
      sectionLabel "Background work"
      p_ [class_ ("mb-2 text-xs " <> mutedClass)] "Each kind of work runs on its own, so one that fails doesn't hold up the others."
      table_ [class_ "w-full text-sm"] $
        tbody_ [class_ "divide-y divide-slate-100 dark:divide-slate-800"] $
          for_ workers $
            \(name, label, rhythm) -> row label (maybe "never ran" stageState (lookup name byStage) <> " · " <> rhythm)
    div_ [class_ cardClass] $ do
      sectionLabel "Papers"
      for_ importLimit $ \n ->
        p_ [class_ "mb-2 text-sm text-amber-600 dark:text-amber-400"] (toHtml ("Imports are limited to the newest " <> count (fromIntegral n) <> " papers per source and run (IMPORT_LIMIT)."))
      table_ [class_ "w-full text-sm"] $
        tbody_ [class_ "divide-y divide-slate-100 dark:divide-slate-800"] $ do
          row "arXiv cs.CL" (count stats.fromArxiv <> latest stats.latestArxiv)
          row "ACL Anthology" (count stats.fromAnthology <> latest stats.latestAnthology)
          row "Venues only" (count stats.fromVenuesOnly <> ", from Semantic Scholar's venue search")
          row "All" (count stats.papers <> ", a paper on arXiv and in the Anthology counts once")
    div_ [class_ cardClass] $ do
      sectionLabel "Enrichment"
      p_ [class_ ("mb-3 text-xs " <> mutedClass)] "Each bar is all papers, split by where they stand in that process."
      div_ [class_ "space-y-4"] $ do
        progress
          "Ready to rank"
          stats.papers
          [ (stats.readiness.ready, "embedded and known to Semantic Scholar or OpenAlex", "bg-emerald-500"),
            (stats.readiness.embeddedOnly, "embedded, no citations or author data yet", "bg-amber-400"),
            (stats.readiness.knownOnly, "known to a source, not embedded yet", "bg-sky-500"),
            (stats.readiness.neither, "neither yet", "bg-slate-300 dark:bg-slate-600")
          ]
        -- The readiness bar sums up the processes below it.
        hr_ [class_ "border-slate-200 dark:border-slate-800"]
        progress
          ("Embedding" <> maybe ", embedder not reachable" (" with " <>) model)
          stats.papers
          [ (stats.embedding.done, "embedded", "bg-emerald-500"),
            (stats.embedding.due, "to embed, or embedded with another model", "bg-sky-500")
          ]
        progress
          "Semantic Scholar"
          stats.papers
          [ (stats.semanticScholar.done, "found", "bg-emerald-500"),
            (stats.semanticScholar.retryLater, "not found, asked again within a day", "bg-amber-400"),
            (stats.semanticScholar.due, "to look up", "bg-sky-500")
          ]
        progress
          "OpenAlex"
          stats.papers
          [ (stats.openAlex.done, "found", "bg-emerald-500"),
            (stats.openAlex.retryLater, "not found, asked again within a day", "bg-amber-400"),
            (stats.openAlex.due, "to look up", "bg-sky-500"),
            (stats.openAlex.notApplicable, "no arXiv id or DOI to look it up by", "bg-slate-300 dark:bg-slate-600")
          ]
        progress
          "Citations from Semantic Scholar"
          stats.papers
          [ (stats.citations.done, "refreshed within a day", "bg-emerald-500"),
            (stats.citations.due, "to refresh", "bg-sky-500"),
            (stats.citations.notApplicable, "not known to Semantic Scholar", "bg-slate-300 dark:bg-slate-600")
          ]
    div_ [class_ cardClass] $ do
      sectionLabel "Included venues"
      case [v | v <- venues, v.included] of
        [] -> p_ [class_ ("text-sm " <> mutedClass)] "No venues included; add them in Settings."
        included -> table_ [class_ "w-full text-sm"] $
          tbody_ [class_ "divide-y divide-slate-100 dark:divide-slate-800"] $
            for_ included $
              \v -> row v.name (count v.papers <> " papers, " <> maybe "waiting for the first harvest" (("harvested " <>) . time) v.harvestedAt)
  where
    byStage = [(r.stage, r) | r <- runs]
    workers =
      [ ("arxiv", "arXiv harvest", "hourly, the last three days"),
        ("anthology", "Anthology", "checked hourly, imported when the dump changed, at most daily"),
        ("venues", "Venue harvest", "hourly, each venue once a day"),
        ("venue-aliases", "Venue aliases", "daily, learned from papers placed by more than one source"),
        ("file-cleanup", "File cleanup", "daily, stored files no PDF refers to any more"),
        ("embeddings", "Embedding", "continuously, newest papers first"),
        ("enrichment", "Semantic Scholar lookup", "continuously, unknown papers again a day later"),
        ("openalex", "OpenAlex lookup", "continuously, found papers again after a week, unknown ones after a day"),
        ("citations", "Citation refresh", "continuously, each paper once a day")
      ]
    stageState run = maybe ("completed " <> time run.finishedAt) (\failure -> "failed " <> time run.finishedAt <> ": " <> failure) run.failure
    -- Segments without papers are left out of both the bar and the legend.
    progress :: Text -> Int64 -> [(Int64, Text, Text)] -> Html ()
    progress title total segments = div_ $ do
      div_ [class_ "mb-1 text-sm font-medium"] (toHtml title)
      div_ [class_ "flex h-2.5 overflow-hidden rounded bg-slate-200 dark:bg-slate-800"] $
        for_ [seg | seg@(n, _, _) <- segments, n > 0] $ \(n, label, colour) ->
          div_ [class_ ("h-full " <> colour), style_ ("width:" <> share n total), title_ (label <> ": " <> count n)] ""
      ul_ [class_ ("mt-1.5 flex flex-wrap gap-x-4 gap-y-1 text-xs " <> mutedClass)] $
        for_ [seg | seg@(n, _, _) <- segments, n > 0] $ \(n, label, colour) ->
          li_ [class_ "flex items-center gap-1.5"] $ do
            span_ [class_ ("inline-block h-2 w-2 rounded-full " <> colour)] ""
            toHtml (count n <> " " <> label <> " (" <> percent n total <> ")")
    share n total = Text.pack (show (if total <= 0 then 0 else fromIntegral n * 100 / (fromIntegral total :: Double))) <> "%"
    row :: Text -> Text -> Html ()
    row label value = tr_ $ do
      td_ [class_ "py-1.5 pr-3 align-top font-medium"] (toHtml label)
      td_ [class_ ("py-1.5 " <> mutedClass)] (toHtml value)
    latest :: Maybe Day -> Text
    latest = maybe "" (\d -> ", latest from " <> Text.pack (formatTime defaultTimeLocale "%d.%m.%Y" d))

time :: UTCTime -> Text
time = Text.pack . formatTime defaultTimeLocale "%d.%m.%Y %H:%M UTC"

count :: Int64 -> Text
count n = Text.intercalate "," (reverse (map Text.reverse (Text.chunksOf 3 (Text.reverse (Text.pack (show n))))))

percent :: Int64 -> Int64 -> Text
percent part whole = Text.pack (show (if whole <= 0 then 0 else part * 100 `div` whole)) <> "%"
