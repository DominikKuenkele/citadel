module Citadel.Web.PaperList (filterForm, venueSuggestions, scoreBar, pagination, emptyState) where

import Citadel.Domain.Scoring (Component (..), Direction (..), Factor (..), ListQuery (..), Scored (..), SortBy (..), pageSize)
import Citadel.Domain.Topic (Topic (..))
import Citadel.Domain.Venue (tierLabel)
import Citadel.Web.Html (buttonClass, hxGet, hxSwap, hxTarget)
import Citadel.Web.ListQuery (listUrl, sortName)
import Control.Monad (unless, when)
import Data.Foldable (for_)
import Data.Int (Int32)
import Data.Maybe (fromMaybe, isJust)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time.Format.ISO8601 (iso8601Show)
import Lucid hiding (for_)
import Lucid.Base (makeAttributes)
import Numeric (showFFloat)

-- Topic chips are plain links so that picking a topic applies immediately. The form
-- reloads the results while typing: only #results is swapped so the search field
-- keeps focus, and the chips come along out of band so their links carry the query.
-- Without JavaScript, pressing Enter still submits it as a plain GET. A partly typed venue
-- matches no papers, so the venue field suggests venues instead of reloading the results.
filterForm :: Text -> Bool -> [Topic] -> ListQuery -> Html ()
filterForm path withDays topics q = div_ [class_ "mb-5 space-y-3"] $ do
  div_ [id_ "topic-chips", class_ "-mx-1 flex gap-2 overflow-x-auto px-1 pb-1 sm:flex-wrap sm:overflow-visible"] $ do
    chip (q.topicId == Nothing) (listUrl path q {topicId = Nothing, minRelevance = Nothing, page = 1}) "All topics"
    for_ topics $ \topic ->
      chip (q.topicId == Just topic.topicId) (listUrl path q {topicId = Just topic.topicId, page = 1}) topic.name
  form_
    [ method_ "get",
      action_ path,
      hxGet path,
      makeAttributes "hx-trigger" "input[target.name!='venue'] delay:350ms, submit",
      makeAttributes "hx-sync" "this:replace",
      hxTarget "#results",
      makeAttributes "hx-select" "#results",
      makeAttributes "hx-select-oob" "#topic-chips, #filter-count",
      hxSwap "outerHTML",
      makeAttributes "hx-push-url" "true",
      class_ "rounded-xl border border-slate-200 bg-white shadow-sm dark:border-slate-800 dark:bg-slate-900"
    ]
    $ do
      for_ q.topicId $ \topicId -> input_ [type_ "hidden", name_ "topic", value_ (showText topicId)]
      for_ q.group $ \group -> input_ [type_ "hidden", name_ "group", value_ (showText group)]
      when q.groupView $ input_ [type_ "hidden", name_ "tree", value_ "on"]
      div_ [class_ "flex items-center gap-2 pr-2"] $ do
        label_ [class_ "flex min-w-0 flex-1 items-center gap-2.5 pl-3.5"] $ do
          searchIcon
          input_
            [ type_ "search",
              name_ "q",
              placeholder_ "Search title, abstract, authors…",
              value_ (fromMaybe "" q.search),
              makeAttributes "aria-label" "Search",
              class_ "w-full min-w-0 border-0 bg-transparent py-3 text-[15px] text-slate-900 placeholder:text-slate-400 focus:outline-none dark:text-slate-100 dark:placeholder:text-slate-500"
            ]
        -- Small screens fold the controls away; the count tells which are in effect.
        button_
          [ type_ "button",
            makeAttributes "aria-controls" "filter-controls",
            makeAttributes "aria-expanded" "false",
            makeAttributes "onclick" "var open = document.getElementById('filter-controls').toggleAttribute('data-open'); this.setAttribute('aria-expanded', open)",
            class_ "inline-flex shrink-0 items-center gap-1.5 rounded-lg bg-slate-100 px-2.5 py-1.5 text-xs font-medium text-slate-700 sm:hidden dark:bg-slate-800 dark:text-slate-200"
          ]
          $ do
            "Filters"
            span_ [id_ "filter-count", class_ "text-blue-600 dark:text-blue-400"] (when (activeFilters > 0) (toHtml ("· " <> showText activeFilters)))
      div_ [id_ "filter-controls", class_ "hidden flex-wrap items-center gap-2 border-t border-slate-100 px-2.5 py-2 data-open:flex sm:flex dark:border-slate-800"] $ do
        when withDays
          $ segments "Period"
          $ [ segment "days" "" "All" (q.days == Nothing && q.from == Nothing && q.to == Nothing) clearRange,
              segment "days" "7" "7 days" (q.days == Just 7) clearRange,
              segment "days" "30" "30 days" (q.days == Just 30) clearRange,
              segment "days" "365" "1 year" (q.days == Just 365) clearRange
            ]
            <> [segment "days" (showText d) (showText d <> " days") True clearRange | Just d <- [q.days], d `notElem` [7, 30, 365]]
        pill $ do
          calendarIcon
          input_ [type_ "date", name_ "from", value_ (foldMap (Text.pack . iso8601Show) q.from), makeAttributes "aria-label" "Published from", clearPeriod, class_ dateClass]
          span_ [class_ "text-slate-400"] "–"
          input_ [type_ "date", name_ "to", value_ (foldMap (Text.pack . iso8601Show) q.to), makeAttributes "aria-label" "Published until", clearPeriod, class_ dateClass]
        pill $ do
          span_ [class_ "text-slate-500 dark:text-slate-400"] "Venue"
          input_
            [ type_ "search",
              name_ "venue",
              placeholder_ "any",
              autocomplete_ "off",
              value_ (fromMaybe "" q.venue),
              makeAttributes "aria-label" "Venue",
              hxGet "/venue-suggestions",
              makeAttributes "hx-trigger" "input changed delay:200ms",
              makeAttributes "hx-include" "closest form",
              makeAttributes "hx-vals" ("{\"path\": \"" <> path <> "\"}"),
              hxTarget "#venue-suggestions",
              hxSwap "innerHTML",
              class_ "w-28 border-0 bg-transparent p-0 text-xs text-slate-900 placeholder:text-slate-400 focus:outline-none dark:text-slate-100"
            ]
        for_ q.topicId $ \_ -> pill $ do
          span_ [class_ "text-slate-500 dark:text-slate-400"] "Min. fit"
          input_ [type_ "number", name_ "min", step_ "0.01", min_ "0", max_ "1", placeholder_ "any", value_ (foldMap (fixed 2) q.minRelevance), class_ "w-14 border-0 bg-transparent p-0 text-xs text-slate-900 focus:outline-none dark:text-slate-100"]
        div_ [class_ "flex items-center gap-2 sm:ml-auto"] $ do
          pill $ do
            span_ [class_ "text-slate-500 dark:text-slate-400"] "Sort"
            select_ [name_ "sort", makeAttributes "aria-label" "Sort by", class_ "border-0 bg-transparent p-0 pr-1 text-xs font-medium text-slate-900 focus:outline-none dark:text-slate-100 dark:[color-scheme:dark]"] $
              for_ [minBound .. maxBound] $ \by ->
                option_ (value_ (sortName by) : [selected_ "selected" | by == q.sortBy]) (toHtml (sortLabel by))
          segments "Sort direction" [segment "dir" "desc" "↓" (q.direction == Descending) mempty, segment "dir" "asc" "↑" (q.direction == Ascending) mempty]
          -- The group view always folds the cards, to show many beside the tree.
          unless q.groupView $
            segments "View" [segment "view" "" "Cards" (not q.compact) mempty, segment "view" "compact" "Compact" q.compact mempty]
      div_ [id_ "venue-suggestions"] mempty
  where
    activeFilters =
      length . filter id $
        [ isJust q.days,
          isJust q.from || isJust q.to,
          isJust q.venue,
          isJust (q.topicId *> q.minRelevance),
          q.sortBy /= ByTotal || q.direction /= Descending
        ]
    -- A period and a date range would contradict each other, so setting one empties the other.
    clearRange = makeAttributes "oninput" "this.form.elements.from.value='';this.form.elements.to.value='';"
    clearPeriod = makeAttributes "oninput" (if withDays then "this.form.querySelectorAll('[name=days]').forEach(function(r){r.checked=false});" else "")
    dateClass = "border-0 bg-transparent p-0 text-xs text-slate-900 focus:outline-none dark:text-slate-100 dark:[color-scheme:dark]"
    pill :: Html () -> Html ()
    pill = label_ [class_ "inline-flex items-center gap-1.5 rounded-lg bg-slate-100 px-2.5 py-1.5 text-xs dark:bg-slate-800"]
    segments :: Text -> [Html ()] -> Html ()
    segments name options = div_ [class_ "inline-flex rounded-lg bg-slate-100 p-0.5 dark:bg-slate-800", role_ "radiogroup", makeAttributes "aria-label" name] (sequence_ options)
    segment :: Text -> Text -> Text -> Bool -> Attributes -> Html ()
    segment name value label checked extra =
      label_ [class_ "cursor-pointer"] $ do
        input_ ([type_ "radio", name_ name, value_ value, class_ "peer sr-only", extra] <> [checked_ | checked])
        span_
          [ class_ "block rounded-md px-2.5 py-1 text-xs font-medium text-slate-500 transition-colors peer-checked:bg-white peer-checked:text-slate-900 peer-checked:shadow-sm peer-focus-visible:ring-2 peer-focus-visible:ring-blue-500 hover:text-slate-700 dark:text-slate-400 dark:peer-checked:bg-slate-700 dark:peer-checked:text-slate-100 dark:hover:text-slate-200"
          ]
          (toHtml label)
    chip :: Bool -> Text -> Text -> Html ()
    chip active href label =
      a_
        [ href_ href,
          class_ $
            "shrink-0 rounded-full border px-3 py-1.5 text-xs font-medium transition-colors "
              <> if active
                then "border-blue-600 bg-blue-600 text-white shadow-sm"
                else "border-slate-200 bg-white text-slate-700 hover:border-slate-300 hover:bg-slate-50 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-300 dark:hover:bg-slate-800"
        ]
        (toHtml label)
    sortLabel = \case
      ByTotal -> "Total score" :: Text
      ByTopic -> "Topic fit"
      ByText -> "Text match"
      ByRecency -> "Recency"
      ByCitations -> "Citations"
      ByAuthors -> "Author reputation"
      ByVenue -> "Venue tier"

-- Links rather than values for the field, so picking one applies it at once; long names
-- wrap instead of widening the list.
venueSuggestions :: Text -> ListQuery -> [(Text, Maybe Text, Int)] -> Html ()
venueSuggestions path q venues =
  unless (null venues) $
    ul_ [class_ "max-h-72 overflow-y-auto border-t border-slate-100 py-1 dark:border-slate-800"] $
      for_ venues $ \(venue, example, papers) -> li_ $
        a_ [href_ (listUrl path q {venue = Just venue, page = 1}), class_ "flex items-baseline gap-2 px-3.5 py-1.5 text-xs hover:bg-slate-50 dark:hover:bg-slate-800"] $ do
          span_ [class_ "font-medium text-slate-900 dark:text-slate-100"] (toHtml venue)
          for_ example $ \e -> when (e /= venue) $ span_ [class_ "min-w-0 text-slate-500 dark:text-slate-400"] (toHtml e)
          span_ [class_ "ml-auto shrink-0 tabular-nums text-slate-400"] (toHtml (showText papers))

searchIcon :: Html ()
searchIcon = toHtmlRaw @Text "<svg viewBox=\"0 0 20 20\" class=\"h-4 w-4 shrink-0 text-slate-400\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2\" aria-hidden=\"true\"><circle cx=\"9\" cy=\"9\" r=\"6\"/><path d=\"m14 14 4 4\"/></svg>"

calendarIcon :: Html ()
calendarIcon = toHtmlRaw @Text "<svg viewBox=\"0 0 20 20\" class=\"h-3.5 w-3.5 shrink-0 text-slate-400\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2\" aria-hidden=\"true\"><rect x=\"3\" y=\"4\" width=\"14\" height=\"13\" rx=\"2\"/><path d=\"M3 8h14M7 2v4M13 2v4\"/></svg>"

-- Each segment's width is the component's share of the weighted mean, so the bar
-- adds up to the total score.
scoreBar :: Scored -> [Maybe Int32] -> Html ()
scoreBar scored hIndexes = details_ [class_ "group mt-2"] $ do
  summary_ [class_ "flex cursor-pointer list-none items-center gap-2 [&::-webkit-details-marker]:hidden"] $ do
    div_ [class_ "flex h-2.5 flex-1 overflow-hidden rounded bg-slate-200 dark:bg-slate-800"] $
      for_ scored.components $ \c ->
        div_ [style_ ("width:" <> percent (share c * c.value) <> ";background:" <> colour c.factor), title_ (label c.factor <> ": " <> percent c.value)] ""
    span_ [class_ ("min-w-9 text-right text-xs font-bold " <> totalColour)] (toHtml (percent scored.total))
    span_ [class_ "text-[10px] text-slate-400 transition-transform group-open:rotate-180"] "▼"
  div_ [class_ "mt-2 space-y-1.5 text-xs"] $ do
    for_ scored.components $ \c ->
      div_ [class_ "grid grid-cols-[76px_1fr_40px] items-center gap-2 sm:grid-cols-[88px_1fr_44px_150px]"] $ do
        span_ [class_ "text-slate-500 dark:text-slate-400"] (toHtml (label c.factor))
        div_ [class_ "h-1.5 overflow-hidden rounded bg-slate-200 dark:bg-slate-800"] $
          div_ [class_ "h-full", style_ ("width:" <> percent c.value <> ";background:" <> colour c.factor)] ""
        span_ [class_ "text-right text-slate-600 dark:text-slate-300"] (toHtml (percent c.value))
        span_ [class_ "hidden text-slate-400 sm:block"] (toHtml (rawLabel c <> " · weight " <> fixed 2 c.weight))
    for_ scored.textMatch $ \match ->
      div_ [class_ "grid grid-cols-[76px_1fr_40px] items-center gap-2 sm:grid-cols-[88px_1fr_44px_150px]"] $ do
        span_ [class_ "text-slate-500 dark:text-slate-400"] "Text match"
        div_ [class_ "h-1.5 overflow-hidden rounded bg-slate-200 dark:bg-slate-800"] $
          div_ [class_ "h-full", style_ ("width:" <> percent match <> ";background:#16a34a")] ""
        span_ [class_ "text-right text-slate-600 dark:text-slate-300"] (toHtml (percent match))
        span_ [class_ "hidden text-slate-400 sm:block"] "sort only, not in total"
  where
    authorPositions = case hIndexes of
      [] -> ""
      [only] -> " · " <> hIndex only
      first : rest -> " · first " <> hIndex first <> " · last " <> hIndex (last rest)
    hIndex = maybe "?" showText
    totalWeight = sum (map (.weight) scored.components)
    share c = if totalWeight <= 0 then 0 else c.weight / totalWeight
    totalColour
      | scored.total >= 0.6 = "text-emerald-600 dark:text-emerald-400"
      | scored.total >= 0.35 = "text-amber-600 dark:text-amber-400"
      | otherwise = "text-slate-500 dark:text-slate-400"
    label :: Factor -> Text
    label = \case
      TopicFit -> "Topic fit"
      Recency -> "Recency"
      Citations -> "Citations"
      AuthorReputation -> "Author rep."
      VenueTier -> "Venue"
    colour :: Factor -> Text
    colour = \case
      TopicFit -> "#8b5cf6"
      Recency -> "#0ea5e9"
      Citations -> "#f59e0b"
      AuthorReputation -> "#ec4899"
      VenueTier -> "#10b981"
    rawLabel c = case c.factor of
      TopicFit -> "cosine " <> fixed 3 c.raw
      Recency -> fixed 0 c.raw <> " days old"
      AuthorReputation -> "h-index " <> fixed 1 c.raw <> authorPositions
      VenueTier -> tierLabel (toEnum (round c.raw))
      Citations -> fixed 0 c.raw <> " citations"

pagination :: Text -> ListQuery -> Int -> Html ()
pagination path q total = when (pages > 1) $
  div_ [class_ "mt-6 flex flex-wrap items-center justify-center gap-2"] $ do
    pageLink (q.page > 1) 1 "First"
    pageLink (q.page > 1) (q.page - 1) "Prev"
    span_ [class_ "px-3.5 py-1.5 text-sm text-slate-500 dark:text-slate-400"] (toHtml (showText q.page <> " / " <> showText pages))
    pageLink (q.page < pages) (q.page + 1) "Next"
  where
    pages = max 1 ((total + pageSize - 1) `div` pageSize)
    pageLink enabled target label
      | enabled = a_ [href_ (listUrl path q {page = target}), class_ buttonClass] label
      | otherwise = span_ [class_ (buttonClass <> " cursor-default opacity-60")] label

emptyState :: Text -> Html ()
emptyState message = div_ [class_ "p-8 text-center text-slate-500 sm:p-16 dark:text-slate-400"] (toHtml message)

percent :: Double -> Text
percent x = fixed 0 (x * 100) <> "%"

fixed :: Int -> Double -> Text
fixed digits x = Text.pack (showFFloat (Just digits) x "")

showText :: (Show a) => a -> Text
showText = Text.pack . show
