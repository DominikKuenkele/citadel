module Citadel.Web.Pages.Settings (settingsPage, weightsForm, venuesSection) where

import Citadel.Db.Venues (VenueRow (..))
import Citadel.Domain.Scoring (Weights (..))
import Citadel.Web.Html (Tab (..), buttonClass, cardClass, hxPost, hxSwap, hxTarget, inputClass, layout, mutedClass, pageHeader, primaryButtonClass, sectionLabel)
import Control.Monad (when)
import Data.Foldable (for_)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (defaultTimeLocale, formatTime)
import Lucid hiding (for_)
import Lucid.Base (makeAttributes)
import Numeric (showFFloat)

settingsPage :: Weights -> [VenueRow] -> Html ()
settingsPage weights venues = layout SettingsTab "Settings" $
  section_ [class_ "space-y-4"] $ do
    pageHeader "Settings" "How the total score of a paper is put together, and which venues are imported."
    weightsForm False weights
    venuesSection Nothing venues

-- Venues come from the papers already stored, ranked by how many of them Semantic
-- Scholar places there; ACL venues mostly arrive through the Anthology anyway.
venuesSection :: Maybe Text -> [VenueRow] -> Html ()
venuesSection message venues = div_ [id_ "venues", class_ cardClass] $ do
  sectionLabel "Venues"
  p_ [class_ ("mb-3 text-xs " <> mutedClass)] "arXiv cs.CL and the ACL Anthology are always imported. Included venues add their papers from Semantic Scholar, all years once and then daily."
  for_ message $ \m -> p_ [class_ "mb-3 rounded-md border border-amber-300 bg-amber-50 px-3 py-2 text-sm text-amber-800 dark:border-amber-700 dark:bg-amber-950 dark:text-amber-200"] (toHtml m)
  form_ [hxPost "/settings/venues/add", hxTarget "#venues", hxSwap "outerHTML", class_ "mb-3 flex flex-col gap-2 sm:flex-row"] $ do
    input_ [name_ "name", placeholder_ "Add a venue by name or abbreviation, e.g. ICASSP", required_ "required", class_ (inputClass <> " flex-1")]
    button_ [type_ "submit", class_ buttonClass] "Add venue"
  table_ [class_ "w-full text-sm"] $ do
    thead_ $ tr_ [class_ ("text-left text-xs " <> mutedClass)] $ do
      th_ [class_ "py-1 font-medium"] "Venue"
      th_ [class_ "py-1 text-right font-medium"] "Your papers"
      th_ [class_ "py-1 font-medium"] ""
    tbody_ [class_ "divide-y divide-slate-100 dark:divide-slate-800"] $ for_ venues row
  where
    row :: VenueRow -> Html ()
    row venue = tr_ $ do
      td_ [class_ "py-1.5 pr-2"] $ do
        toHtml venue.name
        when (venue.viaAnthology * 2 > venue.papers) $
          span_ [class_ ("ml-2 text-xs " <> mutedClass)] "mostly via the Anthology"
        for_ venue.harvestedAt $ \at ->
          span_ [class_ ("ml-2 text-xs " <> mutedClass)] (toHtml ("harvested " <> Text.pack (formatTime defaultTimeLocale "%d.%m. %H:%M" at)))
        when (venue.included && venue.harvestedAt == Nothing) $
          span_ [class_ "ml-2 text-xs text-amber-600 dark:text-amber-400"] "waiting for the next run"
      td_ [class_ "py-1.5 pr-2 text-right tabular-nums"] (toHtml (Text.pack (show venue.papers)))
      td_ [class_ "py-1.5 text-right"] $
        form_ [hxPost (if venue.included then "/settings/venues/exclude" else "/settings/venues/include"), hxTarget "#venues", hxSwap "outerHTML"] $ do
          input_ [type_ "hidden", name_ "name", value_ venue.name]
          button_ [type_ "submit", class_ (actionClass venue.included)] (if venue.included then "✓ Included" else "Include")
    actionClass :: Bool -> Text
    actionClass active =
      "rounded border px-2.5 py-1 text-xs "
        <> if active
          then "border-blue-200 bg-blue-50 text-blue-600 dark:border-blue-800 dark:bg-blue-950 dark:text-blue-300"
          else "border-slate-300 bg-white text-slate-500 hover:bg-slate-50 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-400 dark:hover:bg-slate-800"

-- The slider and the number field mirror each other; only the number is submitted.
weightsForm :: Bool -> Weights -> Html ()
weightsForm saved weights = form_ [hxPost "/settings", hxTarget "this", hxSwap "outerHTML", class_ cardClass] $ do
  sectionLabel "Ranking weights"
  p_ [class_ ("mb-2 text-xs " <> mutedClass)] "The total is the weighted mean of the components, so only the ratio between weights matters. A weight of 0 turns a component off."
  field "topic" "Topic fit" weights.topic
  field "recency" "Recency" weights.recency
  field "citations" "Citations" weights.citations
  field "authors" "Author reputation" weights.authors
  div_ [class_ "mt-3 flex items-center justify-end gap-3"] $ do
    when saved $ span_ [class_ "text-sm text-emerald-600 dark:text-emerald-400"] "Saved"
    button_ [type_ "submit", class_ primaryButtonClass] "Save weights"
  where
    field :: Text -> Text -> Double -> Html ()
    field name label value =
      div_ [class_ "flex flex-col gap-2 border-b border-slate-100 py-2 sm:flex-row sm:items-center sm:gap-3 dark:border-slate-800"] $ do
        span_ [class_ "text-sm text-slate-700 sm:min-w-[90px] dark:text-slate-300"] (toHtml label)
        input_ [type_ "range", min_ "0", max_ "1", step_ "0.01", value_ (fixed value), class_ "w-full flex-1 accent-blue-600", makeAttributes "oninput" "this.nextElementSibling.value = this.value"]
        input_ [type_ "number", name_ name, min_ "0", max_ "1", step_ "0.01", value_ (fixed value), class_ (inputClass <> " w-20 px-2 py-1 sm:w-20"), makeAttributes "oninput" "this.previousElementSibling.value = this.value"]
    fixed x = Text.pack (showFFloat (Just 2) x "")
