module Citadel.Web.Controls (seedControls, seedPicker, seededAs, readingControl, starControl) where

import Citadel.Domain.Topic (Polarity (..), Topic (..))
import Citadel.Web.Html (hxDelete, hxPost, hxSwap, hxTarget)
import Data.Foldable (for_)
import Data.Int (Int64)
import Data.Text (Text)
import Data.Text qualified as Text
import Lucid hiding (for_)
import Lucid.Base (makeAttributes)

-- Clicking the active button clears the seed; clicking the other one switches it.
seedControls :: Int64 -> Int64 -> Maybe Polarity -> Html ()
seedControls topicId paperId current = span_ [class_ "seed inline-flex flex-wrap gap-2"] $ do
  button Positive "More like this"
  button Negative "Less like this"
  where
    base = "/topics/" <> showText topicId <> "/papers/" <> showText paperId
    button :: Polarity -> Text -> Html ()
    button polarity label
      | current == Just polarity = button_ (hxDelete (base <> "/seed") : actionClass True : swap) (toHtml ("✓ " <> label))
      | otherwise = button_ (hxPost (base <> action polarity) : actionClass False : swap) (toHtml label)
    action Positive = "/more"
    action Negative = "/less"
    swap = [hxTarget "closest .seed", hxSwap "outerHTML"]
    actionClass active =
      class_ $
        "rounded border px-2.5 py-1 text-xs "
          <> if active
            then "border-blue-200 bg-blue-50 text-blue-600 dark:border-blue-800 dark:bg-blue-950 dark:text-blue-300"
            else "border-slate-300 bg-white text-slate-500 hover:bg-slate-50 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-400 dark:hover:bg-slate-800"

-- Without a topic selected, a paper can still be made a positive seed of any topic.
seedPicker :: [Topic] -> Int64 -> Html ()
seedPicker topics paperId =
  form_ [hxPost ("/papers/" <> showText paperId <> "/seed"), makeAttributes "hx-trigger" "change", hxTarget "this", hxSwap "outerHTML", class_ "inline-block"] $
    select_ [name_ "topic", makeAttributes "aria-label" "Make this a seed of a topic", class_ "rounded border border-slate-300 bg-white px-2 py-1 text-xs text-slate-500 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-400"] $ do
      option_ [value_ "", selected_ "selected", disabled_ "disabled"] "Seed of topic…"
      for_ topics $ \topic -> option_ [value_ (showText topic.topicId)] (toHtml topic.name)

seededAs :: Text -> Html ()
seededAs topicName = span_ [class_ "inline-block rounded border border-blue-200 bg-blue-50 px-2.5 py-1 text-xs text-blue-600 dark:border-blue-800 dark:bg-blue-950 dark:text-blue-300"] (toHtml ("✓ Seed of " <> topicName))

readingControl :: Int64 -> Bool -> Html ()
readingControl paperId onList =
  toggle "reading" ("/library/to-read/" <> showText paperId) onList (if onList then "Done reading" else "Read later") activeClass (bookmarkIcon onList)
  where
    activeClass = "border-blue-300 bg-blue-50 text-blue-700 dark:border-blue-700 dark:bg-blue-950 dark:text-blue-300"

starControl :: Int64 -> Bool -> Html ()
starControl paperId starred =
  toggle "star" ("/library/starred/" <> showText paperId) starred (if starred then "Unstar" else "Star: worth keeping") activeClass (starIcon starred)
  where
    activeClass = "border-amber-300 bg-amber-50 text-amber-600 dark:border-amber-700 dark:bg-amber-950 dark:text-amber-300"

toggle :: Text -> Text -> Bool -> Text -> Text -> Html () -> Html ()
toggle name url on label activeClass icon =
  span_ [class_ name] $
    button_
      [ if on then hxDelete url else hxPost url,
        hxTarget ("closest ." <> name),
        hxSwap "outerHTML",
        title_ label,
        makeAttributes "aria-label" label,
        class_ $
          "h-8 w-8 rounded-md border leading-none "
            <> if on
              then activeClass
              else "border-slate-300 bg-white text-slate-500 hover:bg-slate-50 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-400 dark:hover:bg-slate-800"
      ]
      icon

bookmarkIcon :: Bool -> Html ()
bookmarkIcon filled =
  toHtmlRaw @Text $
    "<svg viewBox=\"0 0 20 20\" class=\"mx-auto h-4 w-4\" fill=\""
      <> (if filled then "currentColor" else "none")
      <> "\" stroke=\"currentColor\" stroke-width=\"2\" aria-hidden=\"true\"><path d=\"M5 2.5h10v15l-5-3-5 3v-15z\"/></svg>"

starIcon :: Bool -> Html ()
starIcon filled =
  toHtmlRaw @Text $
    "<svg viewBox=\"0 0 20 20\" class=\"mx-auto h-4 w-4\" fill=\""
      <> (if filled then "currentColor" else "none")
      <> "\" stroke=\"currentColor\" stroke-width=\"1.6\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"M10 2.2l2.4 4.9 5.4.8-3.9 3.8.9 5.4-4.8-2.6-4.8 2.6.9-5.4-3.9-3.8 5.4-.8z\"/></svg>"

showText :: (Show a) => a -> Text
showText = Text.pack . show
