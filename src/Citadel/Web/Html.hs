module Citadel.Web.Html
  ( HTML,
    PDF,
    Tab (..),
    layout,
    pageHeader,
    hxGet,
    hxPost,
    hxDelete,
    hxTarget,
    hxSwap,
    cardClass,
    inputClass,
    buttonClass,
    primaryButtonClass,
    mutedClass,
    sectionLabel,
  )
where

import Data.ByteString.Lazy qualified as LBS
import Data.Foldable (for_)
import Data.Text (Text)
import Lucid hiding (for_)
import Lucid.Base (makeAttributes)
import Servant.API (Accept (..), MimeRender (..), MimeUnrender (..))

data HTML

instance Accept HTML where
  contentType _ = "text/html;charset=utf-8"

instance MimeRender HTML (Html ()) where
  mimeRender _ = renderBS

data PDF

instance Accept PDF where
  contentType _ = "application/pdf"

instance MimeRender PDF LBS.ByteString where
  mimeRender _ = id

-- Browsers send an uploaded file with its own type.
instance MimeUnrender PDF LBS.ByteString where
  mimeUnrender _ = Right

data Tab = PapersTab | LibraryTab | TopicsTab | SettingsTab | StatusTab
  deriving stock (Eq)

-- `viewer` is the name of the signed-in user. Wide enough that the library's papers keep a
-- comfortable width beside the group tree.
layout :: Text -> Tab -> Text -> Html () -> Html ()
layout viewer active title content = doctypehtml_ $ do
  head_ $ do
    meta_ [charset_ "utf-8"]
    meta_ [name_ "viewport", content_ "width=device-width, initial-scale=1"]
    title_ (toHtml title <> " · Citadel")
    link_ [rel_ "icon", type_ "image/png", href_ "/static/favicon.png"]
    -- Runs before the stylesheet applies, so a saved dark choice never flashes light first.
    script_ [] themeScript
    script_ [] filterScript
    script_ [] copyScript
    script_ [] pdfScript
    script_ [] menuScript
    link_ [rel_ "stylesheet", href_ "/static/app.css"]
    -- htmx 4.0.1, served from here rather than a CDN.
    script_ [src_ "/static/htmx.min.js", defer_ "defer"] ("" :: Text)
  body_ [class_ "min-h-screen bg-slate-100 text-slate-900 antialiased dark:bg-slate-950 dark:text-slate-100"] $ do
    header_ [class_ "border-b border-slate-200 bg-white px-3 py-2 sm:px-6 sm:py-3 dark:border-slate-800 dark:bg-slate-900"] $
      div_ [class_ "mx-auto flex max-w-6xl items-center gap-x-2 px-6"] $ do
        a_ [href_ "/", makeAttributes "data-tab" ""] $ img_ [src_ "/static/logo.png", alt_ "Citadel", class_ "h-20 w-auto shrink-0 rounded-lg"]
        nav_ [class_ "hidden md:flex md:flex-1 md:items-center md:justify-center md:gap-1"] (navigation active)
        span_ [class_ "hidden truncate text-sm text-slate-500 md:block dark:text-slate-400"] (toHtml viewer)
        themeToggle
        details_ [class_ "relative md:hidden", makeAttributes "data-menu" ""] $ do
          summary_
            [ class_ "flex h-9 w-9 cursor-pointer list-none items-center justify-center rounded-md border border-slate-300 bg-white text-slate-700 [&::-webkit-details-marker]:hidden dark:border-slate-700 dark:bg-slate-900 dark:text-slate-200",
              makeAttributes "aria-label" "Navigation"
            ]
            menuIcon
          nav_ [class_ "absolute right-0 z-10 mt-2 flex w-48 flex-col gap-1 rounded-lg border border-slate-200 bg-white p-2 shadow-lg dark:border-slate-800 dark:bg-slate-900"] (navigation active)
    main_ [class_ "mx-auto max-w-6xl px-3 py-4 sm:px-6 sm:py-6"] content

navigation :: Tab -> Html ()
navigation active = do
  for_ [(PapersTab, "/", "Papers"), (LibraryTab, "/library", "Library")] (tab primary)
  span_ [class_ "mx-2 hidden h-5 w-px bg-slate-300 md:block dark:bg-slate-700", makeAttributes "aria-hidden" "true"] ""
  for_ [(TopicsTab, "/topics", "Topics"), (SettingsTab, "/settings", "Settings"), (StatusTab, "/status", "Status")] (tab secondary)
  where
    primary = "bg-slate-900 text-white dark:bg-slate-100 dark:text-slate-900"
    secondary = "bg-slate-700 text-white dark:bg-slate-300 dark:text-slate-900"
    tab :: Text -> (Tab, Text, Text) -> Html ()
    tab activeClass (t, href, label) =
      a_
        [ href_ href,
          makeAttributes "data-tab" "",
          class_ $
            "rounded-md px-3 py-1.5 text-sm font-medium transition-colors "
              <> if t == active then activeClass else "text-slate-700 hover:bg-slate-100 dark:text-slate-300 dark:hover:bg-slate-800"
        ]
        (toHtml label)

-- Without a saved choice the theme follows the system; storage can be unavailable
-- (private windows, blocked site data), in which case the toggle still works for the page.
themeScript :: Text
themeScript =
  "(function(){var t=null;try{t=localStorage.getItem('theme')}catch(e){}\
  \if(t==='dark'||(t===null&&matchMedia('(prefers-color-scheme: dark)').matches))\
  \document.documentElement.classList.add('dark')})()"

-- Filters live in the URL, so browser back restores them. Switching tabs would lose them,
-- so each page remembers its last filters for the browser tab's session, and a tab link
-- takes the target page's saved filters along.
filterScript :: Text
filterScript =
  "document.addEventListener('click',function(e){\
  \var a=e.target.closest&&e.target.closest('a[data-tab]');if(!a)return;\
  \try{sessionStorage.setItem('filters:'+location.pathname,location.search);\
  \var path=new URL(a.href).pathname,saved=sessionStorage.getItem('filters:'+path);\
  \if(saved)a.href=path+saved}catch(x){}})"

-- Menus are <details data-menu>; a click outside one or Escape closes it.
menuScript :: Text
menuScript =
  "(function(){function close(except){document.querySelectorAll('details[data-menu][open]').forEach(function(d){if(!d.contains(except))d.open=false})}\
  \document.addEventListener('click',function(e){close(e.target)});\
  \document.addEventListener('contextmenu',function(e){close(e.target)});\
  \document.addEventListener('keydown',function(e){if(e.key==='Escape')close(null)})})()"

-- The PDF actions answer with the paper's controls; a refusal answers with its reason.
pdfScript :: Text
pdfScript =
  "function pdfAction(el,id,method,body){fetch('/papers/'+id+'/pdf'+(method==='POST'?'/import':''),{method:method,body:body})\
  \.then(function(r){return r.text().then(function(t){if(!r.ok){alert(t);return}\
  \var controls=el.closest('.library');controls.outerHTML=t;htmx.process(document.querySelector('.library[data-paper-id=\"'+id+'\"]'))})})\
  \.catch(function(){alert('Citadel could not be reached; try again.')})}"

-- Copying needs a secure context, which the deployment behind TLS and localhost both are.
copyScript :: Text
copyScript =
  "function copyFrom(button,url){fetch(url).then(function(r){if(!r.ok)throw r;return r.text()})\
  \.then(function(t){return navigator.clipboard.writeText(t)})\
  \.then(function(){button.dataset.copied='';setTimeout(function(){delete button.dataset.copied},1200)},function(){alert('The BibTeX could not be copied.')})}"

themeToggle :: Html ()
themeToggle =
  button_
    [ type_ "button",
      class_ "ml-auto inline-flex h-9 w-9 items-center justify-center rounded-md border border-slate-300 bg-white text-slate-700 hover:bg-slate-100 md:ml-0 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-200 dark:hover:bg-slate-800",
      title_ "Switch between light and dark mode",
      makeAttributes "aria-label" "Switch between light and dark mode",
      makeAttributes "onclick" "var d=document.documentElement.classList.toggle('dark');try{localStorage.setItem('theme',d?'dark':'light')}catch(e){}"
    ]
    $ do
      toHtmlRaw @Text "<svg viewBox=\"0 0 20 20\" class=\"h-5 w-5 dark:hidden\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2\" aria-hidden=\"true\"><path d=\"M16.5 11.5A7 7 0 0 1 8.5 3.5a7 7 0 1 0 8 8z\"/></svg>"
      toHtmlRaw @Text "<svg viewBox=\"0 0 20 20\" class=\"hidden h-5 w-5 dark:block\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2\" aria-hidden=\"true\"><circle cx=\"10\" cy=\"10\" r=\"3.5\"/><path d=\"M10 1.5v2M10 16.5v2M1.5 10h2M16.5 10h2M4 4l1.4 1.4M14.6 14.6L16 16M4 16l1.4-1.4M14.6 5.4L16 4\"/></svg>"

menuIcon :: Html ()
menuIcon =
  toHtmlRaw
    ("<svg viewBox=\"0 0 20 20\" class=\"h-5 w-5\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2\" aria-hidden=\"true\"><path d=\"M3 5h14M3 10h14M3 15h14\"/></svg>" :: Text)

pageHeader :: Text -> Text -> Html ()
pageHeader title subtitle = div_ $ do
  h1_ [class_ "text-2xl font-bold text-slate-900 dark:text-slate-100"] (toHtml title)
  p_ [class_ "mt-1 text-sm text-slate-600 dark:text-slate-400"] (toHtml subtitle)

sectionLabel :: Text -> Html ()
sectionLabel label = div_ [class_ "mb-1 text-xs font-bold uppercase tracking-wider text-slate-500 dark:text-slate-400"] (toHtml label)

cardClass, inputClass, buttonClass, primaryButtonClass, mutedClass :: Text
cardClass = "rounded-lg border border-slate-200 bg-white p-3 sm:p-4 dark:border-slate-800 dark:bg-slate-900"
inputClass = "rounded-md border border-slate-300 bg-white px-3 py-2 text-sm text-slate-900 dark:border-slate-700 dark:bg-slate-950 dark:text-slate-100"
buttonClass = "rounded-md border border-slate-300 bg-white px-3.5 py-1.5 text-sm text-slate-700 hover:bg-slate-50 dark:border-slate-700 dark:bg-slate-900 dark:text-slate-200 dark:hover:bg-slate-800"
primaryButtonClass = "rounded-md bg-blue-600 px-4 py-2 text-sm text-white hover:bg-blue-700 disabled:opacity-60"
mutedClass = "text-slate-500 dark:text-slate-400"

hxGet, hxPost, hxDelete, hxTarget, hxSwap :: Text -> Attributes
hxGet = makeAttributes "hx-get"
hxPost = makeAttributes "hx-post"
hxDelete = makeAttributes "hx-delete"
hxTarget = makeAttributes "hx-target"
hxSwap = makeAttributes "hx-swap"
