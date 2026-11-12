module Citadel.Sources.Lane
  ( Lane,
    Pacing (..),
    Priority (..),
    Busy (..),
    Verdict (..),
    newLane,
    request,
    judge,
    pauseAfter,
  )
where

import Citadel.Sources.Http (HttpStatusError (..), SourceUnreachable)
import Citadel.Telemetry (annotate, carryContext, gauge, logInfo, traced)
import Control.Concurrent (forkIO, threadDelay)
import Control.Concurrent.MVar (newEmptyMVar, putMVar, takeMVar)
import Control.Concurrent.STM (TVar, atomically, modifyTVar', newTVarIO, orElse, readTVar, readTVarIO, retry, stateTVar, writeTVar)
import Control.Exception (Exception, SomeException, fromException, throwIO, toException, try)
import Control.Monad (forM_, void, when)
import Data.Sequence (Seq (..), (<|), (|>))
import Data.Sequence qualified as Seq
import Data.Text (Text)
import Data.Text qualified as Text
import GHC.Clock (getMonotonicTime)

-- Someone waiting for an answer is told at once rather than kept waiting while the source
-- refuses.
data Lane = Lane
  { name :: Text,
    pacing :: Pacing,
    interactive :: TVar (Seq Job),
    background :: TVar (Seq Job),
    paused :: TVar Bool,
    refusedInARow :: TVar Int
  }

data Pacing = Pacing
  { gap :: Double,
    pause :: Double,
    longestPause :: Double,
    retryDelay :: Double
  }

data Priority = Interactive | Background
  deriving stock (Eq, Show)

data Busy = Busy
  deriving stock (Show)

instance Exception Busy

data Job = Job
  { priority :: Priority,
    run :: IO (Maybe SomeException),
    giveUp :: SomeException -> IO (),
    note :: IO () -> IO (),
    queuedAt :: Double,
    refusals :: Int,
    failures :: Int
  }

data Verdict = Refused | Transient | Fatal
  deriving stock (Eq, Show)

newLane :: Text -> Pacing -> IO Lane
newLane name pacing = do
  lane <- Lane name pacing <$> newTVarIO Seq.empty <*> newTVarIO Seq.empty <*> newTVarIO False <*> newTVarIO 0
  gauge "citadel.source.queue" $
    sequence
      [ (\q -> ([("source", name), ("priority", "interactive")], fromIntegral (Seq.length q))) <$> readTVarIO lane.interactive,
        (\q -> ([("source", name), ("priority", "background")], fromIntegral (Seq.length q))) <$> readTVarIO lane.background
      ]
  gauge "citadel.source.paused" ((\p -> [([("source", name)], if p then 1 else 0)]) <$> readTVarIO lane.paused)
  void (forkIO (work lane 0))
  pure lane

request :: Lane -> Priority -> IO a -> IO a
request lane priority action = traced "lane.request" $ do
  annotate "lane.source" lane.name
  annotate "lane.priority" (Text.toLower (Text.pack (show priority)))
  slot <- newEmptyMVar
  carried <- carryContext
  note <- carryContext
  queuedAt <- getMonotonicTime
  let job =
        Job
          { priority,
            run = carried (try action >>= either (pure . Just) (\answer -> Nothing <$ putMVar slot (Right answer))),
            giveUp = putMVar slot . Left,
            note,
            queuedAt,
            refusals = 0,
            failures = 0
          }
  queued <- atomically $ do
    isPaused <- readTVar lane.paused
    if priority == Interactive && isPaused
      then pure False
      else True <$ modifyTVar' (queueOf lane priority) (|> job)
  if queued then takeMVar slot >>= either throwIO pure else throwIO Busy

work :: Lane -> Double -> IO ()
work lane lastEnd = do
  job <- atomically (next lane.interactive `orElse` next lane.background)
  now <- getMonotonicTime
  sleep (lastEnd + lane.pacing.gap - now)
  started <- getMonotonicTime
  job.note (annotate "lane.waited_s" (started - job.queuedAt))
  outcome <- job.run
  ended <- getMonotonicTime
  job.note $ do
    annotate "lane.refusals" (job.refusals + maybe 0 (\o -> if judge o == Refused then 1 else 0) outcome)
    annotate "lane.failures" (job.failures + maybe 0 (\o -> if judge o == Transient then 1 else 0) outcome)
  case judge <$> outcome of
    Nothing -> atomically (writeTVar lane.refusedInARow 0)
    Just Fatal -> forM_ outcome job.giveUp
    Just Transient
      | job.failures < 3 -> do
          atomically (modifyTVar' (queueOf lane job.priority) (job {failures = job.failures + 1} <|))
          sleep (lane.pacing.retryDelay * 2 ^ job.failures)
      | otherwise -> forM_ outcome job.giveUp
    Just Refused -> do
      inARow <- atomically (stateTVar lane.refusedInARow (\n -> (n + 1, n + 1)))
      if job.priority == Interactive || job.refusals >= 4
        then job.giveUp (toException Busy)
        else atomically (modifyTVar' (queueOf lane job.priority) (job {refusals = job.refusals + 1} <|))
      let seconds = pauseAfter lane.pacing inARow
      job.note (annotate "lane.pause_s" seconds)
      waiting <- atomically $ do
        writeTVar lane.paused True
        stateTVar lane.interactive (,Seq.empty)
      forM_ waiting (\j -> j.giveUp (toException Busy))
      when (inARow == 1 || seconds >= lane.pacing.longestPause) $
        logInfo (lane.name <> " refused a request; pausing it for " <> Text.pack (show (round seconds :: Int)) <> "s")
      sleep seconds
      atomically (writeTVar lane.paused False)
  work lane =<< maybe (pure ended) (const getMonotonicTime) outcome
  where
    next queue =
      readTVar queue >>= \case
        job :<| rest -> job <$ writeTVar queue rest
        Empty -> retry

queueOf :: Lane -> Priority -> TVar (Seq Job)
queueOf lane = \case
  Interactive -> lane.interactive
  Background -> lane.background

judge :: SomeException -> Verdict
judge problem
  | Just (HttpStatusError 429 _) <- fromException problem = Refused
  | Just (HttpStatusError code _) <- fromException problem, code >= 500 = Transient
  | Just (_ :: SourceUnreachable) <- fromException problem = Transient
  | otherwise = Fatal

pauseAfter :: Pacing -> Int -> Double
pauseAfter pacing inARow = min pacing.longestPause (pacing.pause * 2 ^ max 0 (inARow - 1))

sleep :: Double -> IO ()
sleep seconds = when (seconds > 0) (threadDelay (round (seconds * 1000000)))
