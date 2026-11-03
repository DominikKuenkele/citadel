module Citadel.Domain.Library
  ( Entry (..),
    ReadStatus (..),
    Shelf (..),
    onShelf,
    noEntry,
    holdsAnything,
    statusText,
    parseStatus,
    withStatus,
    withStar,
    withNote,
  )
where

import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Text qualified as Text

-- A paper in a user's library, with the user's marks on it.
data Entry = Entry
  { status :: Maybe ReadStatus,
    starred :: Bool,
    note :: Maybe Text
  }
  deriving stock (Eq, Show)

data ReadStatus = ToRead | HaveRead
  deriving stock (Eq, Show, Enum, Bounded)

-- What a paper outside the library is marked with.
noEntry :: Entry
noEntry = Entry {status = Nothing, starred = False, note = Nothing}

-- An entry that holds nothing is removed, so clearing the last mark takes a paper out of
-- the library.
holdsAnything :: Entry -> Bool
holdsAnything entry = entry /= noEntry

-- Which part of the library a list shows.
data Shelf = WholeLibrary | WithStatus ReadStatus | StarredOnly
  deriving stock (Eq, Show)

onShelf :: Shelf -> Maybe Entry -> Bool
onShelf shelf entry = case shelf of
  WholeLibrary -> isJust entry
  WithStatus status -> (entry >>= (.status)) == Just status
  StarredOnly -> maybe False (.starred) entry

statusText :: ReadStatus -> Text
statusText = \case
  ToRead -> "to-read"
  HaveRead -> "read"

parseStatus :: Text -> Maybe ReadStatus
parseStatus text = lookup text [(statusText s, s) | s <- [minBound .. maxBound]]

withStatus :: Maybe ReadStatus -> Entry -> Entry
withStatus status entry = entry {status}

withStar :: Bool -> Entry -> Entry
withStar starred entry = entry {starred}

-- A blank note is no note.
withNote :: Text -> Entry -> Entry
withNote text entry = entry {note = if Text.null (Text.strip text) then Nothing else Just text}
