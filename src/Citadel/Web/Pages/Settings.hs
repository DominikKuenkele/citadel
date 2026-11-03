module Citadel.Web.Pages.Settings (settingsPage, weightsForm, venuesSection, tierTable, tierRow) where

import Citadel.Db.VenueTiers (SourceVenue (..), TierRow (..))
import Citadel.Db.Venues (VenueRow (..))
import Citadel.Domain.Scoring (Weights (..))
import Citadel.Domain.Venue (Tier, ratedTier, tierLabel, tierText)
import Citadel.Web.Html (Tab (..), buttonClass, cardClass, hxGet, hxPost, hxSwap, hxTarget, inputClass, layout, mutedClass, pageHeader, primaryButtonClass, sectionLabel)
import Control.Monad (unless, when)
import Data.Foldable (for_)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (defaultTimeLocale, formatTime)
import Lucid hiding (for_)
import Lucid.Base (makeAttributes)
import Numeric (showFFloat)

settingsPage :: Text -> Weights -> [TierRow] -> [Text] -> [VenueRow] -> Html ()
settingsPage viewer weights tiers mergeTargets venues = layout viewer SettingsTab "Settings" $
  section_ [class_ "space-y-4"] $ do
    pageHeader "Settings" "How the total score of a paper is put together, how venues are rated, and which venues are imported."
    weightsForm False weights
    tiersSection tiers mergeTargets
    venuesSection Nothing venues

-- Tiers are shared, like the venues: they rate the same papers for everyone.
tiersSection :: [TierRow] -> [Text] -> Html ()
tiersSection rows mergeTargets = div_ [class_ cardClass] $ do
  sectionLabel "Venue tiers"
  p_ [class_ ("mb-3 text-xs " <> mutedClass)] "Tier 1 scores 100%, tier 2 70%, workshops 40% and preprints 10%. A venue without a tier counts as a workshop if it is in the ACL Anthology and as a preprint otherwise. Anthology venues go by their id, so ACL includes its short papers and demos. Other sources' names for a venue are learned from papers placed by more than one; where that doesn't work, mark a venue the same as another."
  input_
    [ type_ "search",
      id_ "tier-search",
      name_ "q",
      placeholder_ "Filter venues, e.g. findings or Neural Information",
      hxGet "/settings/tiers",
      makeAttributes "hx-trigger" "input delay:350ms, search",
      hxTarget "#tier-rows",
      hxSwap "outerHTML",
      class_ (inputClass <> " mb-3 w-full")
    ]
  datalist_ [id_ "merge-targets"] $ for_ mergeTargets $ \target -> option_ [value_ target] ""
  tierTable Nothing rows

tierTable :: Maybe Text -> [TierRow] -> Html ()
tierTable message rows = div_ [id_ "tier-rows"] $ do
  for_ message $ \m -> p_ [class_ "mb-3 rounded-md border border-amber-300 bg-amber-50 px-3 py-2 text-sm text-amber-800 dark:border-amber-700 dark:bg-amber-950 dark:text-amber-200"] (toHtml m)
  table_ [class_ "w-full text-sm"] $ do
    thead_ $ tr_ [class_ ("text-left text-xs " <> mutedClass)] $ do
      th_ [class_ "py-1 font-medium"] "Venue"
      th_ [class_ "py-1 text-right font-medium"] "Papers"
      th_ [class_ "py-1 text-right font-medium"] "Tier"
    tbody_ [class_ "divide-y divide-slate-100 dark:divide-slate-800"] $ for_ rows (tierRow False)

-- Merging changes which rows there are, so these answer with the whole table.
tableForm :: Text -> [Attributes]
tableForm path = [hxPost path, hxTarget "#tier-rows", hxSwap "outerHTML", makeAttributes "hx-include" "#tier-search"]

tierRow :: Bool -> TierRow -> Html ()
tierRow saved row = tr_ $ do
  td_ [class_ "py-1.5 pr-2"] $ do
    span_ [class_ "font-medium"] (toHtml row.venue)
    for_ row.example $ \example ->
      when (example /= row.venue) $ span_ [class_ ("ml-2 text-xs " <> mutedClass)] (toHtml (Text.take 80 example))
    unless (null row.aliases) $
      div_ [class_ ("mt-0.5 flex flex-wrap gap-x-3 text-xs " <> mutedClass)] $
        for_ row.aliases $ \alias -> span_ [class_ "inline-flex items-center gap-1"] $ do
          toHtml ((if alias.source == "s2" then "Semantic Scholar: " else "OpenAlex: ") <> Text.take 60 alias.name)
          when alias.manual $
            form_ (tableForm "/settings/tiers/unmerge") $ do
              input_ [type_ "hidden", name_ "source", value_ alias.source]
              input_ [type_ "hidden", name_ "sourceId", value_ alias.sourceId]
              button_ [type_ "submit", title_ "Not the same venue", class_ "hover:text-red-600"] "×"
    unless row.inAnthology $
      details_ [class_ "mt-0.5 text-xs"] $ do
        summary_ [class_ ("cursor-pointer " <> mutedClass)] "Same as…"
        form_ (tableForm "/settings/tiers/merge" <> [class_ "mt-1 flex gap-2"]) $ do
          input_ [type_ "hidden", name_ "venue", value_ row.venue]
          input_ [name_ "target", list_ "merge-targets", required_ "required", placeholder_ "Venue, e.g. emnlp", class_ (inputClass <> " px-2 py-1 text-xs")]
          button_ [type_ "submit", class_ (buttonClass <> " px-2 py-1 text-xs")] "Merge"
  td_ [class_ "py-1.5 pr-2 text-right tabular-nums"] (toHtml (Text.pack (show row.papers)))
  td_ [class_ "py-1.5 text-right"] $
    form_ [hxPost "/settings/tiers", makeAttributes "hx-trigger" "change", hxTarget "closest tr", hxSwap "outerHTML", class_ "inline-flex items-center gap-2"] $ do
      when saved $ span_ [class_ "text-xs text-emerald-600 dark:text-emerald-400"] "Saved"
      input_ [type_ "hidden", name_ "venue", value_ row.venue]
      select_ [name_ "tier", class_ (inputClass <> " px-2 py-1 text-xs")] $ do
        option_ (value_ "" : [selected_ "selected" | row.tier == Nothing]) (toHtml ("Default (" <> tierLabel (ratedTier Nothing row.inAnthology) <> ")"))
        for_ [minBound .. maxBound :: Tier] $ \tier ->
          option_ (value_ (tierText tier) : [selected_ "selected" | row.tier == Just tier]) (toHtml (tierLabel tier))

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
  field "venue" "Venue tier" weights.venue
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
