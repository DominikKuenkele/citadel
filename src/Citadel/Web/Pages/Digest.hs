module Citadel.Web.Pages.Digest (digestPage, verdictBadge) where

import Citadel.Db.Papers (Stats (..))
import Citadel.Domain.Digest (Candidate (..), Similarity (..))
import Citadel.Domain.Paper (StoredPaper (..))
import Citadel.Domain.Topic (Polarity (..), Topic (..))
import Citadel.Web.Html (hxPost, hxSwap, hxTarget, layout)
import Citadel.Web.PaperCard (paperCard)
import Data.Foldable (for_)
import Data.Int (Int64)
import Data.Map.Strict (Map)
import Data.Map.Strict qualified as Map
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Time (Day)
import Lucid hiding (for_)
import Numeric (showFFloat)

digestPage :: Stats -> Day -> Day -> [Topic] -> Map Int64 [(Double, Candidate)] -> Html ()
digestPage stats from to topics ranked = layout "Digest" $ do
  h2_ "Digest"
  form_ [method_ "get"] $ do
    input_ [type_ "date", name_ "from", value_ (showText from)]
    " to "
    input_ [type_ "date", name_ "to", value_ (showText to)]
    button_ "Show"
  debugPanel stats
  if null topics
    then p_ $ do "No topics yet. "; a_ [href_ "/topics"] "Create one"; " and add seed papers."
    else for_ topics $ \topic -> section_ $ do
      h3_ (toHtml topic.name)
      case Map.lookup topic.topicId ranked of
        Nothing -> p_ "No candidates: this topic needs seed papers with embeddings, and the range needs enriched papers."
        Just candidates -> for_ candidates (uncurry (candidateCard topic))

debugPanel :: Stats -> Html ()
debugPanel stats = details_ $ do
  summary_ "Debug"
  ul_ $ do
    li_ (toHtml ("Stored papers: " <> showText stats.papers))
    li_ (toHtml ("Pending enrichment: " <> showText stats.pendingEnrichment))
    li_ (toHtml ("With embedding: " <> showText stats.withEmbedding))
    li_ (toHtml ("Latest publication: " <> maybe "none" showText stats.latestPublication))

candidateCard :: Topic -> Double -> Candidate -> Html ()
candidateCard topic score candidate = paperCard candidate.paper $ do
  p_ . small_ . toHtml $
    "score "
      <> score3 score
      <> " · closest saved "
      <> score3 candidate.similarity.positive
      <> maybe "" ((" · closest dismissed " <>) . score3) candidate.similarity.negative
  div_ [class_ "actions"] $ case candidate.verdict of
    Just verdict -> verdictBadge verdict
    Nothing -> do
      button_ [hxPost (url "save"), hxTarget "closest .actions", hxSwap "innerHTML"] "Save"
      " "
      button_ [hxPost (url "dismiss"), hxTarget "closest .actions", hxSwap "innerHTML"] "Dismiss"
  where
    url action = "/topics/" <> showText topic.topicId <> "/papers/" <> showText candidate.paper.paperId <> "/" <> action

verdictBadge :: Polarity -> Html ()
verdictBadge Positive = mark_ "Saved"
verdictBadge Negative = mark_ "Dismissed"

score3 :: Double -> Text
score3 x = Text.pack (showFFloat (Just 3) x "")

showText :: (Show a) => a -> Text
showText = Text.pack . show
