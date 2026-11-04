module Citadel.Web.PaperCard (Detail (..), paperCard) where

import Citadel.Domain.Library (Group, noEntry)
import Citadel.Domain.Paper (DatePrecision (..), StoredPaper (..))
import Citadel.Domain.Scoring (Signals (..))
import Citadel.Domain.Venue (Tier (..), ratedTier, tierLabel)
import Citadel.Web.Controls (groupChips, libraryControls)
import Citadel.Web.Links (paperUrl, pdfUrl)
import Data.Foldable (for_)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (defaultTimeLocale, formatTime)
import Lucid hiding (for_)
import Lucid.Base (makeAttributes)

-- A compact card shows only its header and the groups it is in, given the user's groups,
-- and can be dragged onto a group in the tree.
data Detail = Summary | FullAbstract | Compact [Group]

-- The abstract toggle is a hidden checkbox styled through `peer-checked`, so
-- "show more" works without any client-side script.
paperCard :: Detail -> Signals -> StoredPaper -> Html () -> Html ()
paperCard detail signals paper extra =
  article_
    ( [class_ ("rounded-lg border border-slate-200 bg-white dark:border-slate-800 dark:bg-slate-900 " <> if compact then "mb-2 p-2.5 sm:px-3" else "mb-3 p-3 sm:p-4")]
        <> [makeAttributes "draggable" "true" | compact]
        <> [makeAttributes "data-paper-id" (Text.pack (show paper.paperId)) | compact]
    )
    $ if compact
      -- Two lines: the title beside the actions, and everything else below it.
      then do
        div_ [class_ "flex items-start justify-between gap-2"] $ do
          h3_ [class_ "min-w-0 pt-1 text-sm font-semibold"] title
          libraryControls paper.paperId (fromMaybe noEntry signals.entry)
        div_ [class_ "mt-0.5 flex flex-wrap items-center gap-x-2.5 gap-y-1 text-xs text-slate-500 dark:text-slate-400"] $ do
          tierBadge
          for_ paper.venue $ span_ [class_ "max-w-[24rem] truncate"] . toHtml
          meta
        for_ [groups | Compact groups <- [detail]] $ \groups -> groupChips groups paper.paperId (fromMaybe noEntry signals.entry)
      else do
        div_ [class_ "mb-1.5 flex flex-wrap items-center justify-between gap-2"] $ do
          div_ [class_ "min-w-0"] $ do
            tierBadge
            for_ paper.venue $ span_ [class_ "text-xs text-slate-500 dark:text-slate-400"] . toHtml
          libraryControls paper.paperId (fromMaybe noEntry signals.entry)
        h3_ [class_ "mb-1 text-[15px] font-semibold"] title
        div_ [class_ "mb-2 flex flex-wrap items-center gap-x-2.5 gap-y-1 text-xs text-slate-500 dark:text-slate-400"] meta
        for_ paper.comment $ p_ [class_ "mb-2 text-xs italic text-slate-500 dark:text-slate-400"] . toHtml
        case detail of
          FullAbstract -> do
            p_ [class_ "text-sm text-slate-700 dark:text-slate-300"] (toHtml paper.abstract)
            for_ (pdfUrl paper.ids) $ \url ->
              p_ [class_ "mt-2"] $
                a_ [href_ url, target_ "_blank", rel_ "noopener noreferrer", class_ "text-xs font-medium text-blue-600 hover:text-blue-700 dark:text-blue-400"] "Open PDF"
          Summary -> do
            input_ [type_ "checkbox", id_ toggleId, class_ "peer sr-only"]
            p_ [class_ "line-clamp-3 text-sm text-slate-700 peer-checked:line-clamp-none dark:text-slate-300"] (toHtml paper.abstract)
            label_ [makeAttributes "for" toggleId, class_ "mt-1 inline-block cursor-pointer text-xs font-medium text-blue-600 peer-checked:hidden hover:text-blue-700 dark:text-blue-400"] "Show more"
            label_ [makeAttributes "for" toggleId, class_ "mt-1 hidden cursor-pointer text-xs font-medium text-blue-600 peer-checked:inline-block hover:text-blue-700 dark:text-blue-400"] "Show less"
          Compact _ -> mempty
        extra
  where
    compact = case detail of
      Compact _ -> True
      _ -> False
    title = maybe (toHtml paper.title) (\url -> a_ [href_ url, target_ "_blank", rel_ "noopener noreferrer", class_ "text-blue-600 hover:underline dark:text-blue-400"] (toHtml paper.title)) (paperUrl paper.ids)
    meta = do
      span_ (toHtml (authorsLabel paper.authors))
      span_ (toHtml (formatTime defaultTimeLocale dateFormat paper.publishedOn))
      for_ paper.citationCount $ \n -> span_ (toHtml (Text.pack (show n) <> " citations"))
    dateFormat = case paper.datePrecision of
      DayPrecision -> "%d.%m.%Y"
      MonthPrecision -> "%b %Y"
      YearPrecision -> "%Y"
    toggleId = "abstract-" <> Text.pack (show paper.paperId)
    tierBadge =
      let tier = ratedTier signals.tier signals.inAnthology
       in span_ [class_ ("mr-2 rounded px-2 py-0.5 text-xs font-semibold text-white " <> tierColour tier)] (toHtml (tierLabel tier))
    tierColour = \case
      Tier1 -> "bg-emerald-600"
      Tier2 -> "bg-blue-600"
      Workshop -> "bg-amber-600"
      Preprint -> "bg-slate-500" :: Text

authorsLabel :: [Text] -> Text
authorsLabel authors
  | length authors > 4 = Text.intercalate ", " (take 4 authors) <> " et al."
  | otherwise = Text.intercalate ", " authors
