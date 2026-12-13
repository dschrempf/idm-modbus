-- |
-- Module      :  Signals
-- Description :  Checks of the signal handlers, on the test process itself
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Signals (signalChecks) where

import Check (Check, expect)
import Control.Concurrent (forkIO, newEmptyMVar, putMVar, takeMVar, threadDelay)
import Control.Exception (finally, fromException, try)
import Data.IORef (atomicModifyIORef', newIORef, readIORef)
import IDM.Navigator.Duration (timeoutAfter)
import IDM.Navigator.Signals (Interruption (..), firstLimit, interruptOnSignals, interruptionExitCode)
import System.Exit (ExitCode (..))
import System.Posix.Signals (Handler (..), installHandler, raiseSignal, sigHUP, sigINT, sigTERM)
import System.Timeout (timeout)

-- | The checks of 'interruptOnSignals' on the test process itself, whose
-- handlers are the defaults again afterwards.
signalChecks :: IO [Check]
signalChecks = do
  seen <- newIORef []
  result <- flip finally restore $ do
    caught <- newEmptyMVar
    worker <- forkIO (try (threadDelay 10000000) >>= putMVar caught)
    interruptOnSignals (\signal -> atomicModifyIORef' seen (\ss -> (ss <> [signal], ()))) worker
    raiseSignal sigHUP
    first <- timeout 2000000 (takeMVar caught)
    -- ignored now, so it neither runs the action nor ends the process
    raiseSignal sigTERM
    threadDelay 100000
    pure first
  signalled <- readIORef seen
  -- an action that never returns, as a print to a pipe no one reads
  held <- flip finally restore $ do
    caught <- newEmptyMVar
    worker <- forkIO (try (threadDelay 10000000) >>= putMVar caught)
    interruptOnSignals (const (threadDelay 10000000)) worker
    raiseSignal sigINT
    timeoutAfter (firstLimit + 2) (takeMVar caught)
  pure
    [ ( "the first of SIGINT, SIGTERM and SIGHUP runs the action and interrupts the thread, and the next is ignored",
        do
          expect (either fromException (const Nothing) <$> result) (Just (Just (Interruption sigHUP)))
          expect signalled [sigHUP]
      ),
      ( "an action on the first signal that does not return holds the interruption back for firstLimit at most",
        expect (either fromException (const Nothing) <$> held) (Just (Just (Interruption sigINT)))
      ),
      ("a signal ends a process with 128 and its number", expect (interruptionExitCode (Interruption sigTERM)) (ExitFailure 143))
    ]
  where
    restore = mapM_ (\signal -> installHandler signal Default Nothing) [sigINT, sigTERM, sigHUP]
