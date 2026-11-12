module Citadel.Sources.LaneSpec (spec) where

import Citadel.Sources.Http (HttpStatusError (..), SourceUnreachable (..))
import Citadel.Sources.Lane
import Control.Concurrent (forkIO, threadDelay)
import Control.Concurrent.MVar (newEmptyMVar, putMVar, readMVar, takeMVar)
import Control.Exception (throwIO, toException, try)
import Control.Monad (void)
import Data.IORef (atomicModifyIORef', newIORef, readIORef)
import Test.Hspec

spec :: Spec
spec = do
  describe "a refusal" $ do
    it "pauses for longer each time in a row, up to the longest pause" $
      map (pauseAfter (Pacing {gap = 1, pause = 60, longestPause = 900, retryDelay = 2})) [1 .. 6]
        `shouldBe` [60, 120, 240, 480, 900, 900]

    it "is told apart from passing troubles and from answers to give up on" $
      map
        judge
        [ toException (HttpStatusError 429 ""),
          toException (HttpStatusError 503 ""),
          toException (SourceUnreachable "api.semanticscholar.org" "it did not answer in time"),
          toException (HttpStatusError 400 ""),
          toException (userError "unparsable")
        ]
        `shouldBe` [Refused, Transient, Transient, Fatal, Fatal]

  describe "a lane" $ do
    it "asks again after refusals until it gets an answer" $ do
      lane <- newLane "test" fast
      answers <- scripted [refuse, refuse, pure "answer"]
      request lane Background answers `shouldReturn` "answer"

    it "gives up on background work refused five times in a row" $ do
      lane <- newLane "test" fast
      answers <- scripted (replicate 5 refuse <> [pure "too late"])
      (try (request lane Background answers) >>= either (\Busy -> pure "busy") pure) `shouldReturn` "busy"

    it "tells someone waiting at once while the source refuses, instead of keeping them waiting" $ do
      lane <- newLane "test" fast {pause = 0.3}
      answers <- scripted [refuse]
      (try (request lane Interactive answers) >>= either (\Busy -> pure "busy") pure) `shouldReturn` "busy"
      (try (request lane Interactive answered) >>= either (\Busy -> pure "busy") pure) `shouldReturn` "busy"
      threadDelay 400000
      request lane Interactive answered `shouldReturn` "answer"

    it "answers someone waiting before queued background work" $ do
      lane <- newLane "test" fast
      gate <- newEmptyMVar
      order <- newIORef []
      let noting :: String -> IO ()
          noting name = atomicModifyIORef' order (\o -> (o <> [name], ()))
      first <- newEmptyMVar
      void (forkIO (request lane Background (readMVar gate >> noting "running") >>= putMVar first))
      threadDelay 50000
      background <- newEmptyMVar
      void (forkIO (request lane Background (noting "background") >>= putMVar background))
      threadDelay 50000
      interactive <- newEmptyMVar
      void (forkIO (request lane Interactive (noting "interactive") >>= putMVar interactive))
      threadDelay 50000
      putMVar gate ()
      mapM_ takeMVar [first, background, interactive]
      readIORef order `shouldReturn` ["running", "interactive", "background"]
  where
    fast = Pacing {gap = 0, pause = 0.01, longestPause = 0.05, retryDelay = 0.01}
    refuse = throwIO (HttpStatusError 429 "")
    answered :: IO String
    answered = pure "answer"
    scripted :: [IO String] -> IO (IO String)
    scripted steps = do
      remaining <- newIORef steps
      pure (atomicModifyIORef' remaining (\case s : rest -> (rest, s); [] -> ([], pure "done")) >>= id)
