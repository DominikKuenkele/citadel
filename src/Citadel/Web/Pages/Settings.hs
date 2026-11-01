module Citadel.Web.Pages.Settings (settingsPage, weightsForm) where

import Citadel.Domain.Scoring (Weights (..))
import Citadel.Web.Html (Tab (..), cardClass, hxPost, hxSwap, hxTarget, inputClass, layout, mutedClass, pageHeader, primaryButtonClass, sectionLabel)
import Control.Monad (when)
import Data.Text (Text)
import Data.Text qualified as Text
import Lucid
import Lucid.Base (makeAttributes)
import Numeric (showFFloat)

settingsPage :: Weights -> Html ()
settingsPage weights = layout SettingsTab "Settings" $
  section_ [class_ "space-y-4"] $ do
    pageHeader "Settings" "How the total score of a paper is put together."
    weightsForm False weights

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
