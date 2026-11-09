{-# LANGUAGE DerivingVia #-}
{-# LANGUAGE StandaloneDeriving #-}
{-# OPTIONS_GHC -Wno-orphans -fconstraint-solver-iterations=0 #-}

module Citadel.Web.JsonSpec (spec) where

import Citadel.Domain.Library (ReadStatus)
import Citadel.Domain.Paper (DatePrecision)
import Citadel.Domain.Scoring (Factor)
import Citadel.Domain.Sync (Change)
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
    it "for the answers to changes" $ property (\s o p i g -> noNulls @SeedState s && noNulls @EntryOutcome o && noNulls @SeedOutcome p && noNulls @ImportOutcome i && noNulls @GroupsOutcome g)
    it "for settings and status" $ property (\t r i v s -> noNulls @TopicsState t && noNulls @RankingWeights r && noNulls @TierTable i && noNulls @VenuesState v && noNulls @StatusReport s)
    it "for app tokens" $ property (\t o -> noNulls @[AppToken] t && noNulls @TokenOutcome o)
    it "for health" $ property (noNulls @Health)
    it "for app logins" $ property (noNulls @LoginOutcome)
    it "for sync" $ property (\c a -> noNulls @SyncChanges c && noNulls @SyncAnswer a)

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

deriving via GenericArbitrary SeedState instance Arbitrary SeedState

deriving via GenericArbitrary EntryOutcome instance Arbitrary EntryOutcome

deriving via GenericArbitrary SeedOutcome instance Arbitrary SeedOutcome

deriving via GenericArbitrary StatusChange instance Arbitrary StatusChange

deriving via GenericArbitrary StarChange instance Arbitrary StarChange

deriving via GenericArbitrary SeedChange instance Arbitrary SeedChange

deriving via GenericArbitrary ImportRequest instance Arbitrary ImportRequest

deriving via GenericArbitrary ImportOutcome instance Arbitrary ImportOutcome

deriving via GenericArbitrary NewGroup instance Arbitrary NewGroup

deriving via GenericArbitrary GroupName instance Arbitrary GroupName

deriving via GenericArbitrary GroupPlace instance Arbitrary GroupPlace

deriving via GenericArbitrary GroupsOutcome instance Arbitrary GroupsOutcome

deriving via GenericArbitrary SeedItem instance Arbitrary SeedItem

deriving via GenericArbitrary NewTopic instance Arbitrary NewTopic

deriving via GenericArbitrary NewSeed instance Arbitrary NewSeed

deriving via GenericArbitrary TopicsState instance Arbitrary TopicsState

deriving via GenericArbitrary RankingWeights instance Arbitrary RankingWeights

deriving via GenericArbitrary TierTable instance Arbitrary TierTable

deriving via GenericArbitrary TierScore instance Arbitrary TierScore

deriving via GenericArbitrary TierItem instance Arbitrary TierItem

deriving via GenericArbitrary VenueAlias instance Arbitrary VenueAlias

deriving via GenericArbitrary VenueSource instance Arbitrary VenueSource

deriving via GenericArbitrary TierChange instance Arbitrary TierChange

deriving via GenericArbitrary VenueMerge instance Arbitrary VenueMerge

deriving via GenericArbitrary VenueUnmerge instance Arbitrary VenueUnmerge

deriving via GenericArbitrary VenueName instance Arbitrary VenueName

deriving via GenericArbitrary VenuesState instance Arbitrary VenuesState

deriving via GenericArbitrary VenueItem instance Arbitrary VenueItem

deriving via GenericArbitrary StatusReport instance Arbitrary StatusReport

deriving via GenericArbitrary Readiness instance Arbitrary Readiness

deriving via GenericArbitrary Progress instance Arbitrary Progress

deriving via GenericArbitrary WorkerItem instance Arbitrary WorkerItem

deriving via GenericArbitrary AppToken instance Arbitrary AppToken

deriving via GenericArbitrary Health instance Arbitrary Health

deriving via GenericArbitrary ClientError instance Arbitrary ClientError

deriving via GenericArbitrary LoginRequest instance Arbitrary LoginRequest

deriving via GenericArbitrary LoginOutcome instance Arbitrary LoginOutcome

deriving via GenericArbitrary LoginExchange instance Arbitrary LoginExchange

deriving via GenericArbitrary NewToken instance Arbitrary NewToken

deriving via GenericArbitrary TokenOutcome instance Arbitrary TokenOutcome

deriving via GenericArbitrary SyncChanges instance Arbitrary SyncChanges

deriving via GenericArbitrary SyncedPaper instance Arbitrary SyncedPaper

deriving via GenericArbitrary SyncRequest instance Arbitrary SyncRequest

deriving via GenericArbitrary SyncAnswer instance Arbitrary SyncAnswer

deriving via GenericArbitrary SyncResult instance Arbitrary SyncResult

deriving via GenericArbitrary NewGroupId instance Arbitrary NewGroupId

deriving via GenericArbitrary Change instance Arbitrary Change
