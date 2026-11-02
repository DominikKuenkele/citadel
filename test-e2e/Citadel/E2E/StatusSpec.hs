module Citadel.E2E.StatusSpec (spec) where

import Citadel.E2E.Harness
import Citadel.E2E.Upstream (Upstream (..))
import Citadel.Pipeline.Ingest (ingestOnce)
import Data.IORef (writeIORef)
import Test.Hspec

spec :: Spec
spec = around withCitadel $
  describe "the status page" $
    it "shows how the last run went, what each source holds and how far enrichment got" $ \c -> do
      exec c "insert into venues (name, query) values ('Interspeech', 'Interspeech')"
      writeIORef c.upstream.s2Down True
      runApp' c ingestOnce
      page <- get c (Just "alice") "/status"
      page `shouldSatisfy` has "Last run failed"
      page `shouldSatisfy` has "arXiv harvest</td><td class=\"py-1.5 text-slate-500 dark:text-slate-400\">completed"
      page `shouldSatisfy` has "Enrichment</td><td class=\"py-1.5 text-slate-500 dark:text-slate-400\">failed"
      page `shouldSatisfy` has "Enriched</td><td class=\"py-1.5 text-slate-500 dark:text-slate-400\">0 of 8 (0%)"
      page `shouldSatisfy` has "Interspeech</td><td class=\"py-1.5 text-slate-500 dark:text-slate-400\">0 papers, waiting for the first harvest"
