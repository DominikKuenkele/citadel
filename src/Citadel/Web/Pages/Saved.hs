module Citadel.Web.Pages.Saved (savedPage) where

import Citadel.Domain.Paper (StoredPaper)
import Citadel.Web.Html (layout)
import Citadel.Web.PaperCard (paperCard)
import Data.Foldable (for_)
import Data.Text (Text)
import Lucid hiding (for_)

savedPage :: [(Text, StoredPaper)] -> Html ()
savedPage papers = layout "Saved" $ do
  h2_ "Saved"
  if null papers
    then p_ "Nothing saved yet."
    else for_ papers $ \(topic, paper) -> paperCard paper (p_ (small_ (toHtml topic)))
