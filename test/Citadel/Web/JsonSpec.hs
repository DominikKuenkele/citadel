{-# LANGUAGE DerivingVia #-}
{-# LANGUAGE StandaloneDeriving #-}
{-# OPTIONS_GHC -Wno-orphans -fconstraint-solver-iterations=0 #-}

module Citadel.Web.JsonSpec (spec) where

import Citadel.Domain.Library (ReadStatus)
import Citadel.Domain.Paper (DatePrecision)
import Citadel.Domain.Scoring (Factor)
import Citadel.Domain.Topic (Polarity)
import Citadel.Domain.Venue (Tier)
import Citadel.Web.Json
import Data.Aeson (ToJSON (..), Value (..))
import Data.Proxy (Proxy (..))
import Servant.OpenApi.Test (validateEveryToJSON)
import Test.Hspec
import Test.QuickCheck (Arbitrary, property)
import Test.QuickCheck.Arbitrary.Generic (GenericArbitrary (..))
import Test.QuickCheck.Instances ()

-- The client's types and checks come from the API's description, so every type the API sends
-- must encode exactly as the description says.
spec :: Spec
spec = describe "the JSON API" $ do
  validateEveryToJSON (Proxy @JsonApi)
  -- The description has optional fields, but no nullable ones, and the client's checks
  -- reject a null where a value is optional.
  describe "never sends null" $ do
    it "for paper pages" $ property (noNulls @PaperPage)
    it "for topics, groups and venues" $ property (\t g v -> noNulls @[TopicItem] t && noNulls @[GroupItem] g && noNulls @[VenueSuggestion] v)
    it "for the answers to changes" $ property (\e s o p i g -> noNulls @EntryState e && noNulls @SeedState s && noNulls @EntryOutcome o && noNulls @SeedOutcome p && noNulls @ImportOutcome i && noNulls @GroupsOutcome g)

noNulls :: forall a. (ToJSON a) => a -> Bool
noNulls = go . toJSON
  where
    go = \case
      Null -> False
      Object o -> all go o
      Array a -> all go a
      _ -> True

deriving via GenericArbitrary Me instance Arbitrary Me

deriving via GenericArbitrary PaperPage instance Arbitrary PaperPage

deriving via GenericArbitrary PaperItem instance Arbitrary PaperItem

deriving via GenericArbitrary Score instance Arbitrary Score

deriving via GenericArbitrary ScoreComponent instance Arbitrary ScoreComponent

deriving via GenericArbitrary LibraryEntry instance Arbitrary LibraryEntry

deriving via GenericArbitrary TopicItem instance Arbitrary TopicItem

deriving via GenericArbitrary GroupItem instance Arbitrary GroupItem

deriving via GenericArbitrary VenueSuggestion instance Arbitrary VenueSuggestion

deriving via GenericArbitrary Factor instance Arbitrary Factor

deriving via GenericArbitrary Tier instance Arbitrary Tier

deriving via GenericArbitrary DatePrecision instance Arbitrary DatePrecision

deriving via GenericArbitrary ReadStatus instance Arbitrary ReadStatus

deriving via GenericArbitrary Polarity instance Arbitrary Polarity

deriving via GenericArbitrary EntryState instance Arbitrary EntryState

deriving via GenericArbitrary SeedState instance Arbitrary SeedState

deriving via GenericArbitrary EntryOutcome instance Arbitrary EntryOutcome

deriving via GenericArbitrary SeedOutcome instance Arbitrary SeedOutcome

deriving via GenericArbitrary StatusChange instance Arbitrary StatusChange

deriving via GenericArbitrary StarChange instance Arbitrary StarChange

deriving via GenericArbitrary NoteChange instance Arbitrary NoteChange

deriving via GenericArbitrary SeedChange instance Arbitrary SeedChange

deriving via GenericArbitrary ImportRequest instance Arbitrary ImportRequest

deriving via GenericArbitrary ImportOutcome instance Arbitrary ImportOutcome

deriving via GenericArbitrary NewGroup instance Arbitrary NewGroup

deriving via GenericArbitrary GroupName instance Arbitrary GroupName

deriving via GenericArbitrary GroupPlace instance Arbitrary GroupPlace

deriving via GenericArbitrary GroupsOutcome instance Arbitrary GroupsOutcome
