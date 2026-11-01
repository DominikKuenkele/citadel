module Citadel.Web.Pages.Topics (topicsPage, topicsList) where

import Citadel.Domain.Topic (Polarity (..), Seed (..), Topic (..))
import Citadel.Web.Html (hxDelete, hxPost, hxTarget, layout)
import Data.Foldable (for_)
import Data.Text (Text)
import Data.Text qualified as Text
import Lucid hiding (for_)

topicsPage :: [Topic] -> [Seed] -> Html ()
topicsPage topics seeds = layout "Topics" $ do
  h2_ "Topics"
  div_ [id_ "topics"] (topicsList Nothing topics seeds)

topicsList :: Maybe Text -> [Topic] -> [Seed] -> Html ()
topicsList message topics seeds = do
  for_ message (p_ . mark_ . toHtml)
  form_ [hxPost "/topics", hxTarget "#topics"] $ do
    input_ [name_ "name", placeholder_ "New topic", required_ "required"]
    button_ "Add topic"
  for_ topics $ \topic -> section_ $ do
    h3_ (toHtml topic.name)
    form_ [hxPost (topicUrl topic <> "/seeds"), hxTarget "#topics"] $ do
      input_ [name_ "arxivId", placeholder_ "arXiv ID, e.g. 2605.19220", required_ "required"]
      button_ "Add seed paper"
    case [s | s <- seeds, s.topicId == topic.topicId] of
      [] -> p_ "No seed papers yet."
      topicSeeds -> table_ $ for_ topicSeeds (seedRow topic)

seedRow :: Topic -> Seed -> Html ()
seedRow topic seed = tr_ $ do
  td_ (if seed.polarity == Positive then "positive" else "negative")
  td_ $ a_ [href_ ("https://arxiv.org/abs/" <> seed.arxivId)] (toHtml seed.title)
  td_ (if seed.hasEmbedding then "embedded" else "pending")
  td_ $ button_ [hxDelete (topicUrl topic <> "/seeds/" <> showText seed.paperId), hxTarget "#topics"] "Remove"

topicUrl :: Topic -> Text
topicUrl topic = "/topics/" <> showText topic.topicId

showText :: (Show a) => a -> Text
showText = Text.pack . show
