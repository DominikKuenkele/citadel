module Citadel.Web.Pages.ReadingList (readingListPage) where

import Citadel.Domain.Paper (StoredPaper)
import Citadel.Domain.Scoring (Scored)
import Citadel.Domain.Topic (Topic)
import Citadel.Web.Html (Tab (..), layout, pageHeader)
import Citadel.Web.ListQuery (ListQuery)
import Citadel.Web.PaperCard (Detail (..), paperCard)
import Citadel.Web.PaperList (emptyState, filterForm, pagination)
import Data.Foldable (for_)
import Lucid hiding (for_)

readingListPage :: [Topic] -> ListQuery -> Int -> [(Scored, StoredPaper)] -> Html ()
readingListPage topics q total papers = layout ReadingListTab "Reading list" $
  section_ [class_ "space-y-4"] $ do
    pageHeader "Reading list" "Papers you put aside to read, with their full abstract."
    filterForm "/reading-list" False topics q
    div_ [id_ "results"] $ do
      if null papers
        then emptyState "Nothing on the reading list matches. Use the bookmark on a paper to add it."
        else for_ papers $ \(_, paper) -> paperCard FullAbstract True paper mempty
      pagination "/reading-list" q total
