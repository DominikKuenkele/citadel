module Citadel.Web.Pages.Status (statusPage) where

import Citadel.Db.Papers (Stats (..))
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
      div_ [class_ "mb-2 h-2.5 overflow-hidden rounded bg-slate-200 dark:bg-slate-800"] $
        div_ [class_ "h-full bg-blue-600", style_ ("width:" <> percent stats.embedded stats.papers)] ""
      table_ [class_ "w-full text-sm"] $
        tbody_ [class_ "divide-y divide-slate-100 dark:divide-slate-800"] $ do
          row "Embedded" (count stats.embedded <> " of " <> count stats.papers <> maybe ", embedder not reachable" (" with " <>) model)
          row "Known to Semantic Scholar" (count stats.enriched <> " of " <> count stats.papers <> " (" <> percent stats.enriched stats.papers <> ")")
          row "Pending" (count stats.pendingEnrichment <> ", of which " <> count stats.askedRecently <> " Semantic Scholar didn't know when last asked; they are asked again a day later")
          row "Citations due" (count stats.citationsDue <> " papers not refreshed within a day")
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
        ("embeddings", "Embedding", "continuously, newest papers first"),
        ("enrichment", "Semantic Scholar lookup", "continuously, unknown papers again a day later"),
        ("citations", "Citation refresh", "continuously, each paper once a day")
      ]
    stageState run = maybe ("completed " <> time run.finishedAt) (\failure -> "failed " <> time run.finishedAt <> ": " <> failure) run.failure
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
