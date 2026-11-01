module Citadel.Web.Pages.Papers (papersPage) where

import Citadel.Domain.Paper (StoredPaper (..))
import Citadel.Domain.Scoring (Scored (..), Signals (..))
import Citadel.Domain.Topic (Topic)
import Citadel.Web.Controls (seedControls, seedPicker)
import Citadel.Web.Html (Tab (..), layout, mutedClass, pageHeader)
import Citadel.Web.ListQuery (ListQuery (..))
import Citadel.Web.PaperCard (Detail (..), paperCard)
import Citadel.Web.PaperList (emptyState, filterForm, pagination, scoreBar)
import Control.Monad (unless)
import Data.Foldable (for_)
import Data.Text (Text)
import Data.Text qualified as Text
import Lucid hiding (for_)

papersPage :: [Topic] -> ListQuery -> Int -> [(Scored, StoredPaper)] -> Html ()
papersPage topics q total papers = layout PapersTab "Papers" $
  section_ [class_ "space-y-4"] $ do
    pageHeader "Papers" "Browse and rank papers by topic fit, recency and citations. Every card shows how its score is made up."
    filterForm "/" True topics q
    div_ [id_ "results"] $ do
      p_ [class_ ("mb-3 text-xs " <> mutedClass)] (toHtml (showText total <> " papers"))
      if null papers
        then emptyState "No papers match these filters."
        else for_ papers $ \(scored, paper) -> paperCard Summary scored.signals paper $ do
          scoreBar scored paper.authorHIndexes
          div_ [class_ "mt-2.5"] $ case q.topicId of
            Just topicId -> seedControls topicId paper.paperId scored.signals.verdict
            Nothing -> unless (null topics) (seedPicker topics paper.paperId)
      pagination "/" q total

showText :: (Show a) => a -> Text
showText = Text.pack . show
