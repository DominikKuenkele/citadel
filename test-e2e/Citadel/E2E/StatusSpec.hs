module Citadel.E2E.StatusSpec (spec) where

import Citadel.E2E.Harness
import Citadel.E2E.Upstream (Upstream (..))
import Citadel.Pipeline.Ingest (runStepsOnce)
import Data.IORef (writeIORef)
import Data.Text (Text)
import Test.Hspec

spec :: Spec
spec = around withCitadel $
  describe "the status page" $
    it "shows how each kind of background work last went, what each source holds and how far embedding and enrichment got" $ \c -> do
      exec c "insert into venues (name, query) values ('Interspeech', 'Interspeech')"
      writeIORef c.upstream.s2Down True
      runApp' c runStepsOnce
      page <- get c (Just "alice") "/status"
      page `shouldSatisfy` has (row "arXiv harvest" "completed")
      page `shouldSatisfy` has (row "Semantic Scholar lookup" "failed")
      -- Semantic Scholar is down, OpenAlex knows none of the papers, and one Anthology paper
      -- has neither an arXiv id nor a DOI.
      page `shouldSatisfy` has "8 embedded, no citations or author data yet (100%)"
      page `shouldSatisfy` has "Embedding with fake-embedder"
      page `shouldSatisfy` has "8 embedded (100%)"
      page `shouldSatisfy` has "8 to look up (100%)"
      page `shouldSatisfy` has "7 not found, asked again within a day (87%)"
      page `shouldSatisfy` has "1 no arXiv id or DOI to look it up by (12%)"
      page `shouldSatisfy` has "8 not known to Semantic Scholar (100%)"
      page `shouldSatisfy` has (row "OpenAlex lookup" "completed")
      page `shouldSatisfy` has (row "Interspeech" "0 papers, waiting for the first harvest")
  where
    row :: Text -> Text -> Text
    row label value = label <> "</td><td class=\"py-1.5 text-slate-500 dark:text-slate-400\">" <> value
