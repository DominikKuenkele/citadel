module Citadel.Web.ListQuerySpec (spec) where

import Citadel.Domain.Scoring (Direction (..), SortBy (..))
import Citadel.Web.ListQuery (ListQuery (..), listUrl, parseListQuery)
import Data.Text qualified as Text
import Data.Text.Encoding (encodeUtf8)
import Data.Time (fromGregorian)
import Network.HTTP.Types (parseQuery)
import Test.Hspec

spec :: Spec
spec = describe "parseListQuery" $ do
  let parse = parseListQuery (Just 7) . parseQuery

  it "starts with the default period on a first visit" $
    (parse "").days `shouldBe` Just 7

  it "leaves the default period out when a date range is given" $ do
    let q = parse "from=2020-01-01&to=2020-12-31"
    (q.days, q.from, q.to) `shouldBe` (Nothing, Just (fromGregorian 2020 1 1), Just (fromGregorian 2020 12 31))

  it "treats emptied fields as no filter" $ do
    let q = parse "q=&days=&from=&topic=&min=&page="
    (q.search, q.days, q.from, q.topicId, q.minRelevance, q.page) `shouldBe` (Nothing, Nothing, Nothing, Nothing, Nothing, 1)

  it "reads sort and direction, defaulting to the total score from high to low" $ do
    ((parse "").sortBy, (parse "").direction) `shouldBe` (ByTotal, Descending)
    ((parse "sort=recency&dir=asc").sortBy, (parse "sort=recency&dir=asc").direction) `shouldBe` (ByRecency, Ascending)

  it "reads back the links it builds" $ do
    let q = parse "q=machine%20translation&from=2024-05-01&topic=3&min=0.4&sort=citations&dir=asc&page=2"
    parse (encodeUtf8 (Text.dropWhile (/= '?') (listUrl "/" q))) `shouldBe` q
