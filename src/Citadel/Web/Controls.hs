module Citadel.Web.Controls (seedControls, seedPicker, seededAs, libraryControls, groupChips) where

import Citadel.Domain.Library (Entry (..), Group (..), ReadStatus (..), groupPath, groupTree, holdsAnything, statusText)
import Citadel.Domain.Topic (Polarity (..), Topic (..))
import Citadel.Web.Html (hxDelete, hxPost, hxSwap, hxTarget)
import Control.Monad (unless, when)
import Data.Foldable (for_)
import Data.Int (Int64)
import Data.Set qualified as Set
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

-- Each control answers with all of them, since putting a paper on the reading list takes it
-- off the read papers and the other way round.
libraryControls :: Int64 -> Entry -> Html ()
libraryControls paperId entry = span_ [class_ "library flex gap-1.5", makeAttributes "data-paper-id" (showText paperId)] $ do
  pdfMenu paperId entry.hasPdf
  toggle "star" "starred" (if entry.starred then "false" else "true") entry.starred (if entry.starred then "Unstar" else "Star: worth keeping") amber (starIcon entry.starred)
  statusToggle ToRead (if onList ToRead then "Take off the reading list" else "Put on the reading list") blue (bookmarkIcon (onList ToRead))
  statusToggle HaveRead (if onList HaveRead then "Mark as not read" else "Mark as read") emerald (checkIcon (onList HaveRead))
  -- Only papers in the library have a citation key.
  when (holdsAnything entry) $
    button_
      [ type_ "button",
        title_ "Copy the BibTeX entry",
        makeAttributes "aria-label" "Copy the BibTeX entry",
        makeAttributes "onclick" ("copyFrom(this, '/papers/" <> showText paperId <> "/bibtex')"),
        class_ "h-8 w-8 rounded-md border border-slate-300 bg-white font-mono text-xs leading-none text-slate-500 hover:bg-slate-50 data-copied:border-emerald-300 data-copied:text-emerald-600 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-400 dark:hover:bg-slate-800"
      ]
      "{}"
  where
    onList status = entry.status == Just status
    statusToggle status label = toggle "status" "status" (if onList status then "" else statusText status) (onList status) label
    toggle :: Text -> Text -> Text -> Bool -> Text -> Text -> Html () -> Html ()
    toggle path field value on label activeClass icon =
      form_ [hxPost ("/papers/" <> showText paperId <> "/" <> path), hxTarget "closest .library", hxSwap "outerHTML"] $ do
        input_ [type_ "hidden", name_ field, value_ value]
        button_
          [ type_ "submit",
            title_ label,
            makeAttributes "aria-label" label,
            makeAttributes "aria-pressed" (if on then "true" else "false"),
            class_ $
              "h-8 w-8 rounded-md border leading-none "
                <> if on
                  then activeClass
                  else "border-slate-300 bg-white text-slate-500 hover:bg-slate-50 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-400 dark:hover:bg-slate-800"
          ]
          icon
    amber = "border-amber-300 bg-amber-50 text-amber-600 dark:border-amber-700 dark:bg-amber-950 dark:text-amber-300"
    blue = "border-blue-300 bg-blue-50 text-blue-700 dark:border-blue-700 dark:bg-blue-950 dark:text-blue-300"
    emerald = "border-emerald-300 bg-emerald-50 text-emerald-700 dark:border-emerald-700 dark:bg-emerald-950 dark:text-emerald-300"

-- The paper's groups as pills that take it out again, and a + pill to add it to another.
-- Every change answers with the pills again.
groupChips :: [Group] -> Int64 -> Entry -> Html ()
groupChips groups paperId entry =
  div_ [class_ "groups mt-1.5 flex flex-wrap items-center gap-1 text-xs", makeAttributes "data-groups-of" (showText paperId)] $ do
    for_ [g | (_, g) <- tree, g.groupId `Set.member` entry.groups] $ \g ->
      span_ [class_ "inline-flex items-center rounded-full bg-slate-100 py-0.5 pl-2 text-slate-700 dark:bg-slate-800 dark:text-slate-200"] $ do
        toHtml (Text.intercalate " / " (groupPath groups g.groupId))
        membership g False [title_ ("Take out of " <> g.name), makeAttributes "aria-label" ("Take out of " <> g.name), class_ "ml-0.5 rounded-full px-1.5 text-slate-400 hover:text-red-600"] "×"
    unless (null groups) $
      details_ [class_ "relative", makeAttributes "data-menu" ""] $ do
        summary_ [class_ "inline-flex cursor-pointer list-none rounded-full border border-dashed border-slate-300 px-2 py-0.5 text-slate-500 hover:border-slate-400 hover:text-slate-700 [&::-webkit-details-marker]:hidden dark:border-slate-700 dark:text-slate-400 dark:hover:text-slate-200", title_ "Add to a group", makeAttributes "aria-label" "Add to a group"] "+"
        div_ [class_ "absolute left-0 z-10 mt-1 max-h-72 w-64 overflow-y-auto rounded-lg border border-slate-200 bg-white p-1 shadow-lg dark:border-slate-800 dark:bg-slate-900"] $
          for_ tree $ \(depth, g) ->
            if g.groupId `Set.member` entry.groups
              then mempty
              else
                membership
                  g
                  True
                  [ makeAttributes "style" ("padding-left:" <> showText (0.5 + fromIntegral depth * 0.9 :: Double) <> "rem"),
                    class_ "block w-full rounded py-1 pr-2 text-left text-slate-700 hover:bg-slate-100 dark:text-slate-200 dark:hover:bg-slate-800"
                  ]
                  (toHtml g.name)
  where
    tree = groupTree groups
    membership :: Group -> Bool -> [Attributes] -> Html () -> Html ()
    membership g member attributes label =
      form_ [hxPost ("/papers/" <> showText paperId <> "/groups"), hxTarget "closest .groups", hxSwap "outerHTML", class_ "contents"] $ do
        input_ [type_ "hidden", name_ "group", value_ (showText g.groupId)]
        input_ [type_ "hidden", name_ "member", value_ (if member then "true" else "false")]
        button_ (type_ "submit" : attributes) label

-- Open, import, upload or remove the paper's PDF; importing or uploading one puts the paper
-- into the library. A click opens a stored PDF, a right-click (a long press on touch
-- screens) the menu.
pdfMenu :: Int64 -> Bool -> Html ()
pdfMenu paperId stored =
  details_ [class_ "relative", makeAttributes "data-menu" ""] $ do
    summary_
      ( [ title_ (if stored then "Open the PDF; right-click for more" else "Add a PDF"),
          makeAttributes "aria-label" (if stored then "PDF" else "Add a PDF"),
          makeAttributes "oncontextmenu" "event.preventDefault(); this.parentNode.open = !this.parentNode.open",
          class_ $
            "flex h-8 cursor-pointer list-none items-center rounded-md border px-2 text-xs font-medium [&::-webkit-details-marker]:hidden "
              <> if stored
                then "border-rose-300 bg-rose-50 text-rose-700 dark:border-rose-700 dark:bg-rose-950 dark:text-rose-300"
                else "border-slate-300 bg-white text-slate-500 hover:bg-slate-50 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-400 dark:hover:bg-slate-800"
        ]
          -- With a PDF, a click opens it and the menu is a right-click away.
          <> [makeAttributes "onclick" ("event.preventDefault(); window.open('" <> url "" <> "', '_blank', 'noopener')") | stored]
      )
      "PDF"
    div_ [class_ "absolute right-0 z-10 mt-1 w-56 rounded-lg border border-slate-200 bg-white p-1 text-xs shadow-lg dark:border-slate-800 dark:bg-slate-900"] $ do
      when stored $ a_ [href_ (url ""), target_ "_blank", rel_ "noopener", class_ item] "Open"
      button_ [type_ "button", makeAttributes "onclick" ("pdfAction(this, " <> showText paperId <> ", 'POST')"), class_ item] (if stored then "Import again from the source" else "Import from the Anthology or arXiv")
      label_ [class_ (item <> " cursor-pointer")] $ do
        if stored then "Replace with a file…" else "Upload a file…"
        input_ [type_ "file", accept_ "application/pdf", class_ "sr-only", makeAttributes "onchange" ("this.files[0] && pdfAction(this, " <> showText paperId <> ", 'PUT', this.files[0])")]
      when stored $ button_ [type_ "button", makeAttributes "onclick" ("confirm('Remove the stored PDF?') && pdfAction(this, " <> showText paperId <> ", 'DELETE')"), class_ (item <> " text-red-600 dark:text-red-400")] "Remove"
  where
    url suffix = "/papers/" <> showText paperId <> "/pdf" <> suffix
    item = "block w-full rounded px-2 py-1.5 text-left text-slate-700 hover:bg-slate-100 dark:text-slate-200 dark:hover:bg-slate-800"

checkIcon :: Bool -> Html ()
checkIcon done =
  toHtmlRaw @Text $
    "<svg viewBox=\"0 0 20 20\" class=\"mx-auto h-4 w-4\" fill=\"none\" stroke=\"currentColor\" stroke-width=\""
      <> (if done then "2.4" else "1.8")
      <> "\" stroke-linecap=\"round\" stroke-linejoin=\"round\" aria-hidden=\"true\"><path d=\"M4 10.5l4 4 8-9\"/></svg>"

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
