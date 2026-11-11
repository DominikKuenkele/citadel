module Citadel.Domain.ScoringSpec (spec) where

import Citadel.Domain.Library (Entry (..), ReadStatus (..), Shelf (..), noEntry)
import Citadel.Domain.Scoring
import Citadel.Domain.Topic (Polarity (..))
import Citadel.Domain.Venue (Tier (..))
import Data.Time (addDays, fromGregorian)
import Test.Hspec

spec :: Spec
spec = do
  describe "relevance" $ do
    it "ignores negative seeds that are less similar than the closest positive one" $
      relevance Similarity {positive = 0.8, negative = Just 0.6} `shouldBe` 0.8

    it "pushes down papers closer to a negative seed than to any positive one" $
      relevance Similarity {positive = 0.7, negative = Just 0.9} `shouldSatisfy` near 0.5

  describe "score" $ do
    it "scales topic fit between the best and the worst paper" $
      map (componentValue TopicFit) (scoreAll today weights True [paper 1 (Just 0.95), paper 2 (Just 0.90), paper 3 (Just 0.85)])
        `shouldSatisfy` and . zipWith near [1, 0.5, 0]

    it "leaves topic fit out when no topic is selected" $
      map (.factor) (concatMap (.components) (scoreAll today weights False [paper 1 Nothing]))
        `shouldBe` [Citations, AuthorReputation, VenueTier]

    it "combines the components as their weighted mean" $
      map (.total) (scoreAll today Weights {topic = 0, citations = 1, authors = 0, venue = 1} False [(paper 1 Nothing) {citationCount = Just 9, tier = Just Workshop, venueKey = Just "ws"}])
        `shouldSatisfy` all (near 0.7)

    it "rates citations per year, the newer of two papers cited at the same rate higher" $
      map
        (componentValue Citations)
        ( scoreAll
            today
            weights
            False
            [ (paper 1 Nothing) {citationCount = Just 5000, publishedOn = addDays (-730) today},
              (paper 2 Nothing) {citationCount = Just 20000, publishedOn = addDays (-2922) today},
              (paper 3 Nothing) {citationCount = Just 40, publishedOn = addDays (-60) today}
            ]
        )
        `shouldSatisfy` \case
          [recent, old, new] -> recent == 1 && old < recent && new > 0 && new < old
          _ -> False

    it "keeps text match out of the total" $
      map (.total) (scoreAll today weights False [(paper 1 Nothing) {textMatch = Just 1}, (paper 2 Nothing) {textMatch = Just 0.1}, paper 3 Nothing])
        `shouldSatisfy` \totals -> and (zipWith (==) totals (drop 1 totals))

    it "log-scales author reputation relative to the highest in the collection" $
      map (componentValue AuthorReputation) (scoreAll today weights False [(paper 1 Nothing) {authorReputation = Just 99}, (paper 2 Nothing) {authorReputation = Just 9}, paper 3 Nothing])
        `shouldSatisfy` and . zipWith near [1, 0.5, 0]

    it "rates a venue by its tier, an unrated one as a workshop, and a paper at no venue as a preprint" $
      map
        (componentValue VenueTier)
        (scoreAll today weights False [(paper 1 Nothing) {tier = Just Tier1, venueKey = Just "acl"}, (paper 2 Nothing) {tier = Just Preprint, venueKey = Just "Qeios"}, (paper 3 Nothing) {venueKey = Just "Interspeech"}, paper 4 Nothing])
        `shouldSatisfy` and . zipWith near [1, 0.1, 0.4, 0.1]

  describe "sortFor"
    $ it "orders search results by how well they match, unless another order is asked for"
    $ [sortFor (Just "bert") Nothing, sortFor Nothing Nothing, sortFor (Just "bert") (Just ByRecency)] `shouldBe` [ByText, ByTotal, ByRecency]

  describe "sortScored" $
    it "sorts recency by date in either direction" $ do
      let old = [(paper 1 Nothing) {publishedOn = fromGregorian 1990 1 1}, (paper 2 Nothing) {publishedOn = fromGregorian 1991 1 1}]
          order direction = map (.signals.paperId) (sortScored ByRecency direction (scoreAll today weights False old))
      (order Descending, order Ascending) `shouldBe` ([2, 1], [1, 2])

  describe "selectionFor" $ do
    let query = ListQuery {search = Nothing, matching = MatchWords, days = Nothing, from = Nothing, to = Nothing, topicId = Nothing, minRelevance = Nothing, venue = Nothing, group = Nothing, sortBy = ByTotal, direction = Descending, page = 1}
        since q = (selectionFor today Nothing [] q).publishedFrom

    it "counts a period back from today and lets the later start win against a start date" $
      map since [query {days = Just 7}, query {days = Just 7, from = Just (fromGregorian 2026 1 1)}, query {days = Just 7, from = Just today}]
        `shouldBe` [Just (addDays (-6) today), Just (addDays (-6) today), Just today]

    it "applies the minimum fit only when a topic is selected" $
      map
        (\q -> (selectionFor today Nothing [] q).minFit)
        [query {minRelevance = Just 0.5}, query {topicId = Just 1, minRelevance = Just 0.5}]
        `shouldBe` [Nothing, Just 0.5]

  describe "selects" $ do
    let withMinimum minimum' = Selection {publishedFrom = Nothing, publishedTo = Nothing, shelf = Nothing, minFit = minimum', inVenue = Nothing, inGroups = Nothing}
        everything = withMinimum Nothing

    it "filters by publication date, shelf, search hits and venue, whatever its case" $
      map
        (\(selection, p) -> selects selection p)
        [ (everything {publishedFrom = Just today}, (paper 1 Nothing) {publishedOn = addDays (-1) today}),
          (everything {publishedTo = Just (addDays (-2) today)}, (paper 6 Nothing) {publishedOn = addDays (-1) today}),
          (everything {shelf = Just (Shelf (Just ToRead) False)}, (paper 2 Nothing) {entry = Just noEntry {status = Just ToRead}}),
          (everything {shelf = Just (Shelf Nothing True)}, (paper 3 Nothing) {entry = Just noEntry {status = Just ToRead}}),
          (everything {shelf = Just (Shelf Nothing True)}, (paper 4 Nothing) {entry = Just noEntry {starred = True}}),
          (everything {inVenue = Just "EMNLP"}, (paper 7 Nothing) {venueKey = Just "emnlp"}),
          (everything {inVenue = Just "emnlp"}, (paper 8 Nothing) {venueKey = Just "acl"}),
          (everything {shelf = Just (Shelf Nothing False)}, (paper 9 Nothing) {entry = Just noEntry {hasPdf = True}}),
          (everything {shelf = Just (Shelf Nothing False)}, paper 10 Nothing),
          (everything {shelf = Just (Shelf (Just ToRead) True)}, (paper 11 Nothing) {entry = Just noEntry {status = Just ToRead, starred = True}}),
          (everything {shelf = Just (Shelf (Just ToRead) True)}, (paper 12 Nothing) {entry = Just noEntry {status = Just ToRead}})
        ]
        `shouldBe` [False, False, True, False, True, True, False, True, False, True, False]

    it "requires the minimum topic fit, except for positive seeds" $
      map
        (selects (withMinimum (Just 0.9)))
        [paper 1 (Just 0.95), paper 2 (Just 0.85), (paper 3 (Just 0.5)) {verdict = Just Positive}]
        `shouldBe` [True, False, True]
  where
    today = fromGregorian 2026 11 1
    weights = defaultWeights
    paper paperId topicFit =
      Signals
        { paperId,
          publishedOn = today,
          citationCount = Nothing,
          authorReputation = Nothing,
          similarity = (\f -> Similarity {positive = f, negative = Nothing}) <$> topicFit,
          verdict = Nothing,
          entry = Nothing,
          tier = Nothing,
          venueKey = Nothing,
          textMatch = Nothing
        }
    scoreAll day w withTopic papers =
      let (lowestFit, highestFit) = fitRange [f | Just f <- map (.similarity) papers]
       in score day w withTopic Scale {lowestFit, highestFit, highestRate = maximum (0 : [citationRate day p.publishedOn (maybe 0 fromIntegral p.citationCount) | p <- papers]), bestReputation = maximum (0 : [r | Just r <- map (.authorReputation) papers])} papers
    componentValue factor scored = sum [c.value | c <- scored.components, c.factor == factor]
    near expected actual = abs (expected - actual) < 1e-9
