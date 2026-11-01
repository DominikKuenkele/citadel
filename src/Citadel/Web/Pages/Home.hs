module Citadel.Web.Pages.Home (homePage) where

import Citadel.Web.Html (layout)
import Data.Int (Int64)
import Lucid

homePage :: Int64 -> Html ()
homePage paperCount = layout "Citadel" $ do
  h1_ "Citadel"
  p_ (toHtml (show paperCount <> " papers stored"))
