-- Each paper's citations are refreshed about weekly, in batches spaced evenly over the week:
-- a batch waits until it is full and its share of the week has passed since the last one.
-- Sent no faster than that, papers refreshed together drift apart over the following weeks
-- instead of falling due together again; a little faster, so a backlog still drains.
module Citadel.Domain.CitationRefresh (batchDue) where

import Data.Int (Int64)
import Data.Time (UTCTime, diffUTCTime, nominalDay)

batchDue :: Int -> UTCTime -> Int64 -> Maybe UTCTime -> [UTCTime] -> Bool
batchDue size now papers lastBatch due =
  not (null due) && spaced && (length due >= size || any overdue due)
  where
    spaced = maybe True (\sent -> diffUTCTime now sent >= spacing) lastBatch
    spacing = realToFrac (0.9 * min 1 (fromIntegral size / fromIntegral papers :: Double)) * week
    -- A library too small to fill a batch.
    overdue refreshed = diffUTCTime now refreshed > week + nominalDay
    week = 7 * nominalDay
