module Citadel.Web.Html (HTML, layout) where

import Data.Text (Text)
import Lucid
import Servant.API (Accept (..), MimeRender (..))

data HTML

instance Accept HTML where
  contentType _ = "text/html;charset=utf-8"

instance MimeRender HTML (Html ()) where
  mimeRender _ = renderBS

layout :: Text -> Html () -> Html ()
layout title content = doctypehtml_ $ do
  head_ $ do
    meta_ [charset_ "utf-8"]
    meta_ [name_ "viewport", content_ "width=device-width, initial-scale=1"]
    title_ (toHtml title)
    script_ [src_ "https://unpkg.com/htmx.org@2.0.4", defer_ "defer"] ("" :: Text)
  body_ content
