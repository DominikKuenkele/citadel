module Citadel.Web.Html (HTML, layout, hxPost, hxDelete, hxTarget, hxSwap) where

import Data.Text (Text)
import Lucid
import Lucid.Base (makeAttributes)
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
    title_ (toHtml title <> " · Citadel")
    link_ [rel_ "stylesheet", href_ "https://cdn.jsdelivr.net/npm/simpledotcss@2.3.3/simple.min.css"]
    script_ [src_ "https://unpkg.com/htmx.org@2.0.4", defer_ "defer"] ("" :: Text)
  body_ $ do
    header_ $ nav_ $ do
      a_ [href_ "/"] "Digest"
      a_ [href_ "/topics"] "Topics"
      a_ [href_ "/reading-list"] "Reading list"
    main_ content

hxPost, hxDelete, hxTarget, hxSwap :: Text -> Attributes
hxPost = makeAttributes "hx-post"
hxDelete = makeAttributes "hx-delete"
hxTarget = makeAttributes "hx-target"
hxSwap = makeAttributes "hx-swap"
