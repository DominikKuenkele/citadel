module Citadel.Web.Pages.Library (libraryPage, shelfPath, shelves) where

import Citadel.Domain.Library (Entry (..), ReadStatus (..), Shelf (..))
import Citadel.Domain.Paper (StoredPaper (..))
import Citadel.Domain.Scoring (ListQuery (..), Scored (..), Signals (..))
import Citadel.Domain.Topic (Topic)
import Citadel.Web.Controls (seedPicker)
import Citadel.Web.Html (Tab (..), hxPost, hxSwap, hxTarget, inputClass, layout, mutedClass, pageHeader)
import Citadel.Web.ListQuery (listUrl)
import Citadel.Web.PaperCard (Detail (..), paperCard)
import Citadel.Web.PaperList (emptyState, filterForm, pagination)
import Control.Monad (unless)
import Data.Foldable (for_)
import Data.Int (Int64)
import Data.Text (Text)
import Data.Text qualified as Text
import Lucid hiding (for_)
import Lucid.Base (makeAttributes)

libraryPage :: Text -> Shelf -> [Topic] -> ListQuery -> Int -> [(Scored, StoredPaper)] -> Html ()
libraryPage viewer shelf topics q total papers = layout viewer LibraryTab "Library" $
  section_ [class_ "space-y-4"] $ do
    pageHeader "Library" "The papers you keep: on your reading list, read or starred, with their full abstract and your notes."
    nav_ [class_ "flex gap-2 overflow-x-auto border-b border-slate-200 dark:border-slate-800"] $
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
    filterForm (shelfPath shelf) False topics q
    div_ [id_ "results"] $ do
      if null papers
        then emptyState (emptyMessage shelf)
        else for_ papers $ \(scored, paper) ->
          paperCard FullAbstract scored.signals paper $ do
            noteField paper.paperId (scored.signals.entry >>= (.note))
            unless (null topics) (div_ [class_ "mt-2.5"] (seedPicker topics paper.paperId))
      pagination (shelfPath shelf) q total
  where
    emptyMessage = \case
      WholeLibrary -> "No paper in your library matches. Star a paper, or put it on your reading list."
      WithStatus ToRead -> "Nothing to read matches. Use the bookmark on a paper to put it aside."
      WithStatus HaveRead -> "No read paper matches. Use the check mark on a paper once you have read it."
      StarredOnly -> "No starred paper matches. Use the star on a paper to keep it."

-- Saved while typing; the answer only confirms it.
noteField :: Int64 -> Maybe Text -> Html ()
noteField paperId note =
  form_ [hxPost ("/papers/" <> showText paperId <> "/note"), makeAttributes "hx-trigger" "input changed delay:800ms", hxTarget "find .saved", hxSwap "innerHTML", class_ "mt-2.5"] $ do
    textarea_ [name_ "note", rows_ "2", placeholder_ "Notes", makeAttributes "aria-label" "Notes", class_ (inputClass <> " w-full text-sm")] (toHtml (maybe "" id note))
    span_ [class_ ("saved text-xs " <> mutedClass)] ""

shelves :: [Shelf]
shelves = [WholeLibrary, WithStatus ToRead, WithStatus HaveRead, StarredOnly]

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
