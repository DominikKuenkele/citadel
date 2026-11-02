module Citadel.Web.Pages.Topics (topicsPage, topicsList) where

import Citadel.Domain.Topic (Polarity (..), Seed (..), Topic (..))
import Citadel.Web.Html (Tab (..), buttonClass, cardClass, hxDelete, hxPost, hxTarget, inputClass, layout, mutedClass, pageHeader, primaryButtonClass)
import Citadel.Web.Links (paperUrl)
import Data.Foldable (for_)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Lucid hiding (for_)

topicsPage :: Text -> [Topic] -> [Seed] -> Html ()
topicsPage viewer topics seeds = layout viewer TopicsTab "Topics" $
  section_ [class_ "space-y-4"] $ do
    pageHeader "Topics" "Each topic is defined by seed papers: papers similar to its positive seeds rank higher, papers closer to a negative seed lower."
    div_ [id_ "topics", class_ "space-y-4"] (topicsList Nothing topics seeds)

topicsList :: Maybe Text -> [Topic] -> [Seed] -> Html ()
topicsList message topics seeds = do
  for_ message $ \m ->
    div_ [class_ "rounded-md border border-amber-300 bg-amber-50 px-3 py-2 text-sm text-amber-800 dark:border-amber-700 dark:bg-amber-950 dark:text-amber-200"] (toHtml m)
  form_ [hxPost "/topics", hxTarget "#topics", class_ (cardClass <> " flex flex-col gap-2 sm:flex-row")] $ do
    input_ [name_ "name", placeholder_ "New topic, e.g. LLM evaluation", required_ "required", class_ (inputClass <> " flex-1")]
    button_ [type_ "submit", class_ primaryButtonClass] "Add topic"
  for_ topics $ \topic -> div_ [class_ cardClass] $ do
    h2_ [class_ "mb-3 text-lg font-semibold"] (toHtml topic.name)
    form_ [hxPost (topicUrl topic <> "/seeds"), hxTarget "#topics", class_ "mb-3 flex flex-col gap-2 sm:flex-row"] $ do
      input_ [name_ "paper", placeholder_ "arXiv or ACL Anthology id or link, e.g. 2605.19220 or 2024.acl-long.1", required_ "required", class_ (inputClass <> " flex-1")]
      button_ [type_ "submit", class_ buttonClass] "Add seed paper"
    case [s | s <- seeds, s.topicId == topic.topicId] of
      [] -> p_ [class_ ("text-sm " <> mutedClass)] "No seed papers yet."
      topicSeeds -> ul_ [class_ "divide-y divide-slate-100 dark:divide-slate-800"] $ for_ topicSeeds (seedRow topic)

seedRow :: Topic -> Seed -> Html ()
seedRow topic seed = li_ [class_ "flex flex-wrap items-center gap-2 py-2 text-sm"] $ do
  polarityBadge seed.polarity
  a_ [href_ (fromMaybe "#" (paperUrl seed.ids)), target_ "_blank", rel_ "noopener noreferrer", class_ "min-w-0 flex-1 text-blue-600 hover:underline dark:text-blue-400"] (toHtml seed.title)
  span_ [class_ ("text-xs " <> mutedClass)] (if seed.hasEmbedding then "embedded" else "no embedding yet")
  button_ [hxDelete (topicUrl topic <> "/seeds/" <> showText seed.paperId), hxTarget "#topics", class_ "rounded border border-slate-300 px-2.5 py-1 text-xs text-slate-500 hover:bg-slate-50 dark:border-slate-700 dark:text-slate-400 dark:hover:bg-slate-800"] "Remove"
  where
    polarityBadge :: Polarity -> Html ()
    polarityBadge Positive = span_ [class_ "rounded bg-emerald-600 px-2 py-0.5 text-xs font-semibold text-white"] "positive"
    polarityBadge Negative = span_ [class_ "rounded bg-rose-600 px-2 py-0.5 text-xs font-semibold text-white"] "negative"

topicUrl :: Topic -> Text
topicUrl topic = "/topics/" <> showText topic.topicId

showText :: (Show a) => a -> Text
showText = Text.pack . show
