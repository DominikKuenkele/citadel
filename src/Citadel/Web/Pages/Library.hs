module Citadel.Web.Pages.Library (libraryPage, shelfPath) where

import Citadel.Domain.Paper (StoredPaper (..))
import Citadel.Domain.Scoring (ListQuery (..), Scored (..), Shelf (..))
import Citadel.Domain.Topic (Topic)
import Citadel.Web.Controls (seedPicker)
import Citadel.Web.Html (Tab (..), layout, pageHeader)
import Citadel.Web.ListQuery (listUrl)
import Citadel.Web.PaperCard (Detail (..), paperCard)
import Citadel.Web.PaperList (emptyState, filterForm, pagination)
import Control.Monad (unless)
import Data.Foldable (for_)
import Data.Text (Text)
import Lucid hiding (for_)

libraryPage :: Text -> Shelf -> [Topic] -> ListQuery -> Int -> [(Scored, StoredPaper)] -> Html ()
libraryPage viewer shelf topics q total papers = layout viewer LibraryTab "Library" $
  section_ [class_ "space-y-4"] $ do
    pageHeader "Library" "Papers to read, with their full abstract, and the ones worth keeping."
    nav_ [class_ "flex gap-2 border-b border-slate-200 dark:border-slate-800"] $
      for_ [ToRead, Starred] $ \s ->
        a_
          [ href_ (listUrl (shelfPath s) q {page = 1}),
            class_ $
              "-mb-px border-b-2 px-3 py-2 text-sm font-medium "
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
          paperCard FullAbstract scored.signals paper $
            unless (null topics) (div_ [class_ "mt-2.5"] (seedPicker topics paper.paperId))
      pagination (shelfPath shelf) q total
  where
    emptyMessage ToRead = "Nothing to read matches. Use the bookmark on a paper to put it aside."
    emptyMessage Starred = "No starred paper matches. Use the star on a paper to keep it."

shelfPath :: Shelf -> Text
shelfPath ToRead = "/library/to-read"
shelfPath Starred = "/library/starred"

shelfLabel :: Shelf -> Text
shelfLabel ToRead = "To read"
shelfLabel Starred = "Starred"
