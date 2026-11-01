module Citadel.Web.Controls (seedControls, readingControl) where

import Citadel.Domain.Topic (Polarity (..))
import Citadel.Web.Html (hxDelete, hxPost, hxSwap, hxTarget)
import Data.Int (Int64)
import Data.Text (Text)
import Data.Text qualified as Text
import Lucid

-- Clicking the active button clears the seed; clicking the other one switches it.
seedControls :: Int64 -> Int64 -> Maybe Polarity -> Html ()
seedControls topicId paperId current = span_ [class_ "seed"] $ do
  button Positive "More like this"
  " "
  button Negative "Less like this"
  where
    base = "/topics/" <> showText topicId <> "/papers/" <> showText paperId
    button :: Polarity -> Text -> Html ()
    button polarity label
      | current == Just polarity = button_ (hxDelete (base <> "/seed") : swap) (toHtml ("✓ " <> label))
      | otherwise = button_ (hxPost (base <> action polarity) : swap) (toHtml label)
    action Positive = "/more"
    action Negative = "/less"
    swap = [hxTarget "closest .seed", hxSwap "outerHTML"]

readingControl :: Int64 -> Bool -> Html ()
readingControl paperId onList =
  span_ [class_ "reading"] $
    if onList
      then button_ (hxDelete url : swap) "✓ On reading list"
      else button_ (hxPost url : swap) "Read later"
  where
    url = "/reading-list/" <> showText paperId
    swap = [hxTarget "closest .reading", hxSwap "outerHTML"]

showText :: (Show a) => a -> Text
showText = Text.pack . show
