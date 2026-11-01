module Citadel.Web.Pages.ReadingList (Filter (..), readingListPage) where

import Citadel.Domain.Digest (Candidate (..), Similarity (..))
import Citadel.Domain.Paper (StoredPaper (..))
import Citadel.Domain.Topic (Topic (..))
import Citadel.Web.Controls (readingControl, seedControls)
import Citadel.Web.Html (layout)
import Citadel.Web.PaperCard (paperCard)
import Data.Foldable (for_)
import Data.Int (Int64)
import Data.Text (Text)
import Data.Text qualified as Text
import Lucid hiding (for_)
import Numeric (showFFloat)

data Filter
  = AllPapers [StoredPaper]
  | ByTopic Int64 [(Double, Candidate)]

readingListPage :: [Topic] -> Double -> Filter -> Html ()
readingListPage topics minRelevance selection = layout "Reading list" $ do
  h2_ "Reading list"
  form_ [method_ "get"] $ do
    select_ [name_ "topic"] $ do
      option_ (value_ "" : [selected_ "selected" | selectedTopic == Nothing]) "All topics"
      for_ topics $ \topic ->
        option_ (value_ (showText topic.topicId) : [selected_ "selected" | selectedTopic == Just topic.topicId]) (toHtml topic.name)
    label_ $ do
      "min. score "
      input_ [type_ "number", name_ "min", step_ "0.01", min_ "0", max_ "1", value_ (score2 minRelevance)]
    button_ "Show"
  case selection of
    AllPapers [] -> p_ "Nothing on the reading list yet."
    AllPapers papers -> for_ papers $ \paper -> paperCard paper (readingControl paper.paperId True)
    ByTopic _ [] -> p_ "No papers on the reading list reach the minimum score for this topic."
    ByTopic topicId ranked -> for_ ranked $ \(score, candidate) -> paperCard candidate.paper $ do
      p_ . small_ . toHtml $ "score " <> score3 score <> " · closest positive " <> score3 candidate.similarity.positive
      p_ $ do
        seedControls topicId candidate.paper.paperId candidate.verdict
        " "
        readingControl candidate.paper.paperId True
  where
    selectedTopic = case selection of
      ByTopic topicId _ -> Just topicId
      AllPapers _ -> Nothing

score2, score3 :: Double -> Text
score2 x = Text.pack (showFFloat (Just 2) x "")
score3 x = Text.pack (showFFloat (Just 3) x "")

showText :: (Show a) => a -> Text
showText = Text.pack . show
