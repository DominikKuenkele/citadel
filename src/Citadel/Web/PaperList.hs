module Citadel.Web.PaperList (filterForm, scoreBar, pagination, emptyState) where

import Citadel.Domain.Scoring (Component (..), Direction (..), ListQuery (..), Scored (..), SortBy (..), pageSize)
import Citadel.Domain.Topic (Topic (..))
import Citadel.Domain.Venue (tierLabel)
import Citadel.Web.Html (buttonClass, hxGet, hxSwap, hxTarget, inputClass)
import Citadel.Web.ListQuery (listUrl, sortName)
import Control.Monad (when)
import Data.Foldable (for_)
import Data.Int (Int32)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time.Format.ISO8601 (iso8601Show)
import Lucid hiding (for_)
import Lucid.Base (makeAttributes)
import Numeric (showFFloat)

-- Topic chips are plain links so that picking a topic applies immediately. The form
-- reloads the results while typing: only #results is swapped so the search field
-- keeps focus, and the chips come along out of band so their links carry the query.
-- Without JavaScript, pressing Enter still submits it as a plain GET.
filterForm :: Text -> Bool -> [Topic] -> ListQuery -> Html ()
filterForm path withDays topics q = div_ [class_ "mb-5"] $ do
  div_ [id_ "topic-chips", class_ "mb-3 rounded-lg border border-slate-200 bg-white p-2.5 dark:border-slate-800 dark:bg-slate-900"] $
    div_ [class_ "flex flex-wrap gap-2"] $ do
      chip (q.topicId == Nothing) (listUrl path q {topicId = Nothing, minRelevance = Nothing, page = 1}) "No topic"
      for_ topics $ \topic ->
        chip (q.topicId == Just topic.topicId) (listUrl path q {topicId = Just topic.topicId, page = 1}) topic.name
  form_
    [ method_ "get",
      action_ path,
      hxGet path,
      makeAttributes "hx-trigger" "input delay:350ms, submit",
      makeAttributes "hx-sync" "this:replace",
      hxTarget "#results",
      makeAttributes "hx-select" "#results",
      makeAttributes "hx-select-oob" "#topic-chips",
      hxSwap "outerHTML",
      makeAttributes "hx-push-url" "true",
      class_ "flex flex-col gap-3 sm:flex-row sm:flex-wrap sm:items-center"
    ]
    $ do
      for_ q.topicId $ \topicId -> input_ [type_ "hidden", name_ "topic", value_ (showText topicId)]
      input_ [type_ "search", name_ "q", placeholder_ "Search title, abstract, authors…", value_ (fromMaybe "" q.search), class_ (inputClass <> " w-full min-w-0 flex-1 sm:min-w-64")]
      when withDays $ label_ [class_ "flex items-center gap-2 text-sm text-slate-700 dark:text-slate-300"] $ do
        "Last"
        input_ [type_ "number", name_ "days", min_ "1", placeholder_ "all", value_ (foldMap showText q.days), clears ["from", "to"], class_ (inputClass <> " w-20")]
        "days"
      label_ [class_ "flex items-center gap-2 text-sm text-slate-700 dark:text-slate-300"] $ do
        if withDays then "or from" else "From"
        input_ [type_ "date", name_ "from", value_ (foldMap (Text.pack . iso8601Show) q.from), clears ["days"], class_ (inputClass <> " px-2")]
        "to"
        input_ [type_ "date", name_ "to", value_ (foldMap (Text.pack . iso8601Show) q.to), clears ["days"], class_ (inputClass <> " px-2")]
      for_ q.topicId $ \_ -> label_ [class_ "flex items-center gap-2 text-sm text-slate-700 dark:text-slate-300"] $ do
        "Min. fit"
        input_ [type_ "number", name_ "min", step_ "0.01", min_ "0", max_ "1", placeholder_ "any", value_ (foldMap (fixed 2) q.minRelevance), class_ (inputClass <> " w-24")]
      select_ [name_ "sort", class_ (inputClass <> " px-2")] $
        for_ [minBound .. maxBound] $ \by ->
          option_ (value_ (sortName by) : [selected_ "selected" | by == q.sortBy]) (toHtml (sortLabel by))
      select_ [name_ "dir", makeAttributes "aria-label" "Sort direction", class_ (inputClass <> " px-2")] $ do
        option_ (value_ "desc" : [selected_ "selected" | q.direction == Descending]) "↓ Highest first"
        option_ (value_ "asc" : [selected_ "selected" | q.direction == Ascending]) "↑ Lowest first"
  where
    -- A period and a date range would contradict each other, so setting one empties the other.
    clears :: [Text] -> Attributes
    clears fields = makeAttributes "oninput" (foldMap (\f -> "this.form.elements." <> f <> ".value='';") [f | f <- fields, withDays || f /= "days"])
    chip :: Bool -> Text -> Text -> Html ()
    chip active href label =
      a_
        [ href_ href,
          class_ $
            "rounded-full border px-3 py-1.5 text-xs font-medium transition-colors "
              <> if active
                then "border-blue-600 bg-blue-600 text-white"
                else "border-slate-200 bg-white text-slate-700 hover:bg-slate-100 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-300 dark:hover:bg-slate-800"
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

-- Each segment's width is the component's share of the weighted mean, so the bar
-- adds up to the total score.
scoreBar :: Scored -> [Maybe Int32] -> Html ()
scoreBar scored hIndexes = details_ [class_ "group mt-2"] $ do
  summary_ [class_ "flex cursor-pointer list-none items-center gap-2 [&::-webkit-details-marker]:hidden"] $ do
    div_ [class_ "flex h-2.5 flex-1 overflow-hidden rounded bg-slate-200 dark:bg-slate-800"] $
      for_ scored.components $ \c ->
        div_ [style_ ("width:" <> percent (share c * c.value) <> ";background:" <> colour c.name), title_ (label c.name <> ": " <> percent c.value)] ""
    span_ [class_ ("min-w-9 text-right text-xs font-bold " <> totalColour)] (toHtml (percent scored.total))
    span_ [class_ "text-[10px] text-slate-400 transition-transform group-open:rotate-180"] "▼"
  div_ [class_ "mt-2 space-y-1.5 text-xs"] $ do
    for_ scored.components $ \c ->
      div_ [class_ "grid grid-cols-[76px_1fr_40px] items-center gap-2 sm:grid-cols-[88px_1fr_44px_150px]"] $ do
        span_ [class_ "text-slate-500 dark:text-slate-400"] (toHtml (label c.name))
        div_ [class_ "h-1.5 overflow-hidden rounded bg-slate-200 dark:bg-slate-800"] $
          div_ [class_ "h-full", style_ ("width:" <> percent c.value <> ";background:" <> colour c.name)] ""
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
    label = \case
      "topic" -> "Topic fit"
      "recency" -> "Recency"
      "citations" -> "Citations"
      "authors" -> "Author rep."
      "venue" -> "Venue"
      other -> other
    colour = \case
      "topic" -> "#8b5cf6"
      "recency" -> "#0ea5e9"
      "citations" -> "#f59e0b"
      "authors" -> "#ec4899"
      "venue" -> "#10b981"
      _ -> "#64748b"
    rawLabel c = case c.name of
      "topic" -> "cosine " <> fixed 3 c.raw
      "recency" -> fixed 0 c.raw <> " days old"
      "authors" -> "h-index " <> fixed 1 c.raw <> authorPositions
      "venue" -> tierLabel (toEnum (round c.raw))
      _ -> fixed 0 c.raw <> " citations"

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
