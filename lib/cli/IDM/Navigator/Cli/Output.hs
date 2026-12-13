-- |
-- Module      :  IDM.Navigator.Cli.Output
-- Description :  Printing on a thread of its own, so that no caller waits for stdout
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- A program that writes to the controller owes it its finals, and a print
-- to a pipe whose reader stopped reading, as a pager scrolled back, blocks
-- until the reader reads again. 'withOutput' hands a program a way to
-- print that queues the print and returns: a thread of its own runs what
-- is queued, in order, so that a round, a signal's line and the finals go
-- on while stdout or stderr waits.
module IDM.Navigator.Cli.Output
  ( Output,
    Printed (..),
    withOutput,
  )
where

import Control.Concurrent (forkIO, killThread)
import Control.Concurrent.STM (atomically, check, isEmptyTQueue, newTQueueIO, newTVarIO, readTQueue, readTVar, writeTQueue, writeTVar)
import Control.Exception (IOException, mask, onException, try)
import Control.Monad (forever, void, when)
import Data.Time (NominalDiffTime)
import IDM.Navigator.Duration (timeoutAfter)

-- | Queue a print, and return at once.
type Output = IO () -> IO ()

-- | Whether the output printed everything queued before the program went
-- on its way out.
data Printed
  = AllPrinted
  | -- | a print still waited after the grace, and it and the ones after it
    -- are dropped. The print holds the lock of its handle, which GHC's
    -- flush of stdout and stderr at the program's exit waits for, so a
    -- program exits without that flush,
    -- 'System.Posix.Process.exitImmediately'.
    Dropped
  deriving (Show, Eq)

-- | Run the action with an 'Output'. Each print queued runs on the output's
-- thread, in the order queued; one that fails, as on a pipe whose reader
-- is gone, is passed over, and the next one runs. On the way out, the
-- action's end or an exception, the output waits at most the grace for
-- what is queued to run, so that a reader who never reads again cannot
-- hold the program.
--
-- A print to stdout or stderr is a foreign call that no exception
-- interrupts, so where a print still waits, its thread is left to the
-- program's exit.
withOutput :: NominalDiffTime -> (Output -> IO a) -> IO (a, Printed)
withOutput grace act = do
  queue <- newTQueueIO
  busy <- newTVarIO False
  let output p = atomically (writeTQueue queue p)
      printing = forever $ do
        p <- atomically (readTQueue queue <* writeTVar busy True)
        void (try p :: IO (Either IOException ()))
        atomically (writeTVar busy False)
      drained = atomically $ do
        empty <- isEmptyTQueue queue
        running <- readTVar busy
        check (empty && not running)
  mask $ \restore -> do
    printer <- forkIO printing
    let finishing = do
          printed <- maybe Dropped (const AllPrinted) <$> timeoutAfter grace drained
          -- a printer that drained waits on its queue, where an exception
          -- reaches it
          when (printed == AllPrinted) (killThread printer)
          pure printed
    x <- restore (act output) `onException` finishing
    (,) x <$> finishing
