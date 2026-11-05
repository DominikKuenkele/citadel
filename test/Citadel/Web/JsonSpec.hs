{-# OPTIONS_GHC -Wno-orphans #-}

module Citadel.Web.JsonSpec (spec) where

import Citadel.Web.Json (JsonApi, Me (..))
import Data.Proxy (Proxy (..))
import Servant.OpenApi.Test (validateEveryToJSON)
import Test.Hspec
import Test.QuickCheck (Arbitrary (..))
import Test.QuickCheck.Instances.Text ()

-- The client's types and checks come from the API's description, so every type the API sends
-- must encode exactly as the description says.
spec :: Spec
spec = describe "the JSON API" $ validateEveryToJSON (Proxy @JsonApi)

instance Arbitrary Me where
  arbitrary = Me <$> arbitrary
