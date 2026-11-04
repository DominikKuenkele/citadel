module Citadel.Web.Pages.Library (libraryPage, shelfPath, shelves, shelfName) where

import Citadel.Domain.Library (Entry (..), Group (..), ReadStatus (..), Shelf (..), groupPath, groupTree, noEntry)
import Citadel.Domain.Paper (StoredPaper (..))
import Citadel.Domain.Scoring (ListQuery (..), Scored (..), Signals (..))
import Citadel.Domain.Topic (Topic)
import Citadel.Web.Controls (groupChips, seedPicker)
import Citadel.Web.Html (Tab (..), cardClass, hxPost, hxSwap, hxTarget, inputClass, layout, mutedClass, pageHeader, sectionLabel)
import Citadel.Web.ListQuery (listUrl)
import Citadel.Web.PaperCard (Detail (..), paperCard)
import Citadel.Web.PaperList (emptyState, filterForm, pagination)
import Control.Monad (unless)
import Data.Foldable (for_)
import Data.Int (Int64)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Lucid hiding (for_)
import Lucid.Base (makeAttributes)

libraryPage :: Text -> Shelf -> [Topic] -> [Group] -> ListQuery -> Int -> [(Scored, StoredPaper)] -> Html ()
libraryPage viewer shelf topics groups q total papers = layout viewer LibraryTab "Library" $
  section_ [class_ "space-y-4"] $ do
    pageHeader "Library" "The papers you keep: on your reading list, read or starred, with their full abstract and your notes."
    div_ [class_ "flex items-end justify-between gap-3 border-b border-slate-200 dark:border-slate-800"] $ do
      nav_ [class_ "flex gap-2 overflow-x-auto"] $
        for_ shelves $ \s ->
          a_
            [ href_ (listUrl (shelfPath s) q {page = 1}),
              class_ $
                "-mb-px shrink-0 border-b-2 px-3 py-2 text-sm font-medium "
                  <> if s == shelf
                    then "border-blue-600 text-blue-600 dark:border-blue-400 dark:text-blue-400"
                    else "border-transparent text-slate-500 hover:text-slate-700 dark:text-slate-400 dark:hover:text-slate-200"
            ]
            (toHtml (shelfLabel s))
      div_ [class_ "mb-1.5 flex shrink-0 gap-2"] $ do
        label_
          [ title_ "Import a .bib file; or paste BibTeX anywhere on this page. With a group open, the entries go into it.",
            class_ "cursor-pointer rounded-md border border-slate-300 bg-white px-2.5 py-1 text-xs font-medium text-slate-600 hover:bg-slate-50 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-300 dark:hover:bg-slate-800"
          ]
          $ do
            "Import BibTeX"
            input_ [type_ "file", accept_ ".bib,text/x-bibtex,text/plain", makeAttributes "data-import-bibtex" "", class_ "sr-only"]
        button_
          [ type_ "button",
            title_ "Copy the BibTeX of the papers listed here",
            makeAttributes "onclick" ("copyFrom(this, '" <> listUrl "/library/export.bib" q {page = 1} <> "&shelf=" <> shelfName shelf <> "')"),
            class_ "rounded-md border border-slate-300 bg-white px-2.5 py-1 text-xs font-medium text-slate-600 hover:bg-slate-50 data-copied:border-emerald-300 data-copied:text-emerald-600 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-300 dark:hover:bg-slate-800"
          ]
          "Copy BibTeX"
        a_
          [ href_ (listUrl path q {groupView = not q.groupView, page = 1}),
            makeAttributes "aria-pressed" (if q.groupView then "true" else "false"),
            class_ $
              "rounded-md border px-2.5 py-1 text-xs font-medium "
                <> if q.groupView
                  then "border-blue-300 bg-blue-50 text-blue-700 dark:border-blue-700 dark:bg-blue-950 dark:text-blue-300"
                  else "border-slate-300 bg-white text-slate-600 hover:bg-slate-50 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-300 dark:hover:bg-slate-800"
          ]
          "Groups"
    script_ [src_ "/static/import.js"] ("" :: Text)
    if q.groupView
      then div_ [class_ "grid gap-4 lg:grid-cols-[16rem_minmax(0,1fr)]"] $ do
        aside_ [class_ "lg:sticky lg:top-4 lg:self-start"] (groupTreePanel path groups q)
        div_ [class_ "min-w-0 space-y-4"] listing
      else do
        for_ q.group $ \group ->
          p_ [class_ "text-sm"] $ do
            span_ [class_ mutedClass] "Group: "
            span_ [class_ "font-medium"] (toHtml (Text.intercalate " / " (groupPath groups group)))
            a_ [href_ (listUrl path q {group = Nothing, page = 1}), class_ "ml-2 text-xs text-blue-600 hover:text-blue-700 dark:text-blue-400", makeAttributes "aria-label" "Show all groups"] "×"
        listing
  where
    path = shelfPath shelf
    listing = do
      filterForm path False topics q
      div_ [id_ "results"] $ do
        if null papers
          then emptyState (emptyMessage shelf)
          else for_ papers $ \(scored, paper) ->
            if q.compact || q.groupView
              then paperCard (Compact groups) scored.signals paper mempty
              else paperCard FullAbstract scored.signals paper $ do
                noteField paper.paperId (scored.signals.entry >>= (.note))
                unless (null groups) (groupChips groups paper.paperId (fromMaybe noEntry scored.signals.entry))
                unless (null topics) (div_ [class_ "mt-2.5"] (seedPicker topics paper.paperId))
        pagination path q total
    emptyMessage = \case
      WholeLibrary -> "No paper in your library matches. Star a paper, or put it on your reading list."
      WithStatus ToRead -> "Nothing to read matches. Use the bookmark on a paper to put it aside."
      WithStatus HaveRead -> "No read paper matches. Use the check mark on a paper once you have read it."
      StarredOnly -> "No starred paper matches. Use the star on a paper to keep it."

-- Groups are links that filter by them, and drop targets for paper cards; the lists are
-- sortable, so dragging a group orders it among its siblings or nests it under another.
-- Adding, renaming and deleting happen in place; see static/tree.js.
groupTreePanel :: Text -> [Group] -> ListQuery -> Html ()
groupTreePanel path groups q = div_ [id_ "group-tree", class_ (cardClass <> " text-sm"), makeAttributes "data-input-class" inputRowClass] $ do
  sectionLabel "Groups"
  a_ [href_ (listUrl path q {group = Nothing, page = 1}), class_ (rowClass (q.group == Nothing) <> " block")] "All papers"
  branch Nothing
  button_ [type_ "button", makeAttributes "data-add-group" "", class_ ("mt-1 w-full rounded px-2 py-1 text-left text-xs font-medium text-blue-600 hover:bg-slate-100 dark:text-blue-400 dark:hover:bg-slate-800")] "+ New group"
  p_ [class_ ("mt-2 text-xs " <> mutedClass)] "Drag groups to order or nest them, and papers onto a group to add them."
  script_ [src_ "/static/sortable.min.js"] ("" :: Text)
  script_ [src_ "/static/tree.js"] ("" :: Text)
  where
    branch :: Maybe Int64 -> Html ()
    branch parent =
      ul_ [class_ ("group-list min-h-1.5 " <> maybe "" (const "pl-3") parent), makeAttributes "data-parent" (maybe "" showText parent)] $
        for_ [g | (_, g) <- groupTree groups, g.parentId == parent] $ \g ->
          li_ [makeAttributes "data-group-id" (showText g.groupId)] $ do
            div_ [class_ "group/row flex items-center rounded hover:bg-slate-100 dark:hover:bg-slate-800"] $ do
              a_
                [ href_ (listUrl path q {group = Just g.groupId, page = 1}),
                  makeAttributes "draggable" "false",
                  makeAttributes "data-drop-group" (showText g.groupId),
                  makeAttributes "data-group-path" (Text.intercalate " / " (groupPath groups g.groupId)),
                  makeAttributes "data-name" g.name,
                  class_ (rowClass (q.group == Just g.groupId) <> " min-w-0 flex-1 cursor-grab")
                ]
                (toHtml g.name)
              iconButton [makeAttributes "data-rename-group" (showText g.groupId)] ("Rename " <> g.name) "✎"
              iconButton [makeAttributes "data-add-group" (showText g.groupId)] ("Add a group to " <> g.name) "+"
              iconButton [makeAttributes "data-delete-group" (showText g.groupId), makeAttributes "data-name" g.name] ("Delete " <> g.name) "×"
            branch (Just g.groupId)
    rowClass active =
      "truncate rounded px-2 py-1 transition-colors "
        <> if active then "font-medium text-blue-600 dark:text-blue-400" else "text-slate-700 dark:text-slate-300"
    -- Shown on hover, and always where nothing can hover.
    iconButton attributes label icon =
      button_
        ( [ type_ "button",
            title_ label,
            makeAttributes "aria-label" label,
            class_ "h-6 w-6 shrink-0 rounded text-slate-400 opacity-0 hover:bg-slate-200 hover:text-slate-700 focus:opacity-100 group-hover/row:opacity-100 [@media(hover:none)]:opacity-100 dark:hover:bg-slate-700 dark:hover:text-slate-200"
          ]
            <> attributes
        )
        icon
    inputRowClass = inputClass <> " w-full px-2 py-1 text-sm"

-- Saved while typing; the answer only confirms it.
noteField :: Int64 -> Maybe Text -> Html ()
noteField paperId note =
  form_ [hxPost ("/papers/" <> showText paperId <> "/note"), makeAttributes "hx-trigger" "input changed delay:800ms", hxTarget "find .saved", hxSwap "innerHTML", class_ "mt-2.5"] $ do
    textarea_ [name_ "note", rows_ "2", placeholder_ "Notes", makeAttributes "aria-label" "Notes", class_ (inputClass <> " w-full text-sm")] (toHtml (maybe "" id note))
    span_ [class_ ("saved text-xs " <> mutedClass)] ""

shelves :: [Shelf]
shelves = [WholeLibrary, WithStatus ToRead, WithStatus HaveRead, StarredOnly]

-- The shelf as the export names it.
shelfName :: Shelf -> Text
shelfName = \case
  WholeLibrary -> ""
  WithStatus ToRead -> "reading-list"
  WithStatus HaveRead -> "read"
  StarredOnly -> "starred"

shelfPath :: Shelf -> Text
shelfPath = \case
  WholeLibrary -> "/library"
  WithStatus ToRead -> "/library/reading-list"
  WithStatus HaveRead -> "/library/read"
  StarredOnly -> "/library/starred"

shelfLabel :: Shelf -> Text
shelfLabel = \case
  WholeLibrary -> "All"
  WithStatus ToRead -> "Reading list"
  WithStatus HaveRead -> "Read"
  StarredOnly -> "Starred"

showText :: (Show a) => a -> Text
showText = Text.pack . show
