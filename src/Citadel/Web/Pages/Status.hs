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

statusPage :: Text -> Maybe Int -> Stats -> [Run] -> [VenueRow] -> Html ()
statusPage viewer importLimit stats runs venues = layout viewer StatusTab "Status" $
  section_ [class_ "space-y-4"] $ do
    pageHeader "Status" "What the hourly run last did, and how far Semantic Scholar has enriched the papers."
    div_ [class_ cardClass] $ do
      sectionLabel "Hourly run"
      case lookup "ingest" byStage of
        Nothing -> p_ [class_ ("mb-2 text-sm " <> mutedClass)] "No run has finished yet."
        Just run -> case run.failure of
          Nothing -> p_ [class_ "mb-2 text-sm text-emerald-600 dark:text-emerald-400"] (toHtml ("Last run finished " <> time run.finishedAt))
          Just failure ->
            p_ [class_ "mb-2 rounded-md border border-rose-300 bg-rose-50 px-3 py-2 text-sm text-rose-800 dark:border-rose-800 dark:bg-rose-950 dark:text-rose-200"] $
              toHtml ("Last run failed " <> time run.finishedAt <> ": " <> failure)
      table_ [class_ "w-full text-sm"] $
        tbody_ [class_ "divide-y divide-slate-100 dark:divide-slate-800"] $
          for_ stages $
            \(name, label) -> row label (maybe "never" stageState (lookup name byStage))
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
      sectionLabel "Semantic Scholar"
      div_ [class_ "mb-2 h-2.5 overflow-hidden rounded bg-slate-200 dark:bg-slate-800"] $
        div_ [class_ "h-full bg-blue-600", style_ ("width:" <> percent stats.enriched stats.papers)] ""
      table_ [class_ "w-full text-sm"] $
        tbody_ [class_ "divide-y divide-slate-100 dark:divide-slate-800"] $ do
          row "Enriched" (count stats.enriched <> " of " <> count stats.papers <> " (" <> percent stats.enriched stats.papers <> ")")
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
    stages =
      [ ("arxiv", "arXiv harvest"),
        ("anthology", "Anthology check"),
        ("venues", "Venue harvest"),
        ("enrichment", "Enrichment"),
        ("citations", "Citation refresh")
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
