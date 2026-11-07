module Citadel.E2E.StatusSpec (spec) where

import Citadel.E2E.Harness
import Citadel.E2E.Upstream (Upstream (..))
import Citadel.Pipeline.Ingest (runStepsOnce)
import Data.Aeson (FromJSON, Value, decodeStrict, parseJSON, withObject, (.:), (.:?))
import Data.Aeson.Types (Parser)
import Data.IORef (writeIORef)
import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Text.Encoding (encodeUtf8)
import Test.Hspec

spec :: Spec
spec = around withCitadel $
  describe "the status report" $
    it "tells how each kind of background work last went, what each source holds and how far embedding and enrichment got" $ \c -> do
      exec c "insert into venues (name, query) values ('Interspeech', 'Interspeech')"
      writeIORef c.upstream.s2Down True
      runApp' c runStepsOnce
      report <- get c (Just "alice") "/api/status"
      let failed :: Text -> Maybe Bool
          failed stage = lookup stage (maybe [] runs (decodeStrict (encodeUtf8 report.body)))
      failed "arxiv" `shouldBe` Just False
      failed "enrichment" `shouldBe` Just True
      failed "openalex" `shouldBe` Just False
      -- Semantic Scholar is down, OpenAlex knows none of the papers, and one Anthology paper
      -- has neither an arXiv id nor a DOI.
      report `shouldSatisfy` has "\"model\":\"fake-embedder\""
      report `shouldSatisfy` has "\"readiness\":{\"ready\":0,\"embeddedOnly\":8,\"knownOnly\":0,\"neither\":0}"
      report `shouldSatisfy` has "\"embedding\":{\"done\":8,\"retryLater\":0,\"due\":0,\"notApplicable\":0}"
      report `shouldSatisfy` has "\"semanticScholar\":{\"done\":0,\"retryLater\":0,\"due\":8,\"notApplicable\":0}"
      report `shouldSatisfy` has "\"openAlex\":{\"done\":0,\"retryLater\":7,\"due\":0,\"notApplicable\":1}"
      report `shouldSatisfy` has "\"citations\":{\"done\":0,\"retryLater\":0,\"due\":0,\"notApplicable\":8}"
      report `shouldSatisfy` has "{\"name\":\"Interspeech\",\"papers\":0,\"mostlyViaAnthology\":false,\"included\":true}"

-- The workers of a report, each with whether it failed.
newtype Runs = Runs {runs :: [(Text, Bool)]}

instance FromJSON Runs where
  parseJSON = withObject "report" $ \report -> Runs <$> (report .: "workers" >>= traverse run)
    where
      run :: Value -> Parser (Text, Bool)
      run = withObject "run" $ \r -> (,) <$> r .: "stage" <*> (isJust @Text <$> r .:? "failure")
