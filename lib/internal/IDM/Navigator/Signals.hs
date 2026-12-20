-- |
-- Module      :  IDM.Navigator.Signals
-- Description :  Turning the first SIGINT, SIGTERM or SIGHUP into an exception, so that a writer's finals go out
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- A program that writes owes the controller its final values on every
-- exit ("IDM.Navigator.Drive"), and one that holds the installer level owes
-- it the leave ("IDM.Navigator.Web.Installer"). Both run in an exception
-- handler, which a signal reaches only as an exception: GHC throws one for
-- SIGINT, but SIGTERM and SIGHUP end the process without it, as SIGHUP does
-- where the ssh session a program runs in drops.
--
-- Nothing here installs a handler of its own accord: a program calls
-- 'interruptOnSignals' once, in its main thread, before it begins what the
-- finals end. The first of the three signals then ignores all three from
-- then on, runs the program's action, as its record of the signal, for
-- 'firstLimit' at most, and throws an 'Interruption' to that thread. The
-- limit keeps an action that waits, as for a stdout no one reads, from
-- holding the interruption back. A connection's pause after a request
-- holds it back further, by one pause at most, since no exception cuts the
-- pause short ('IDM.Navigator.Duration.pausedAfter'), so that the finals go
-- out a pause after the last request. The exit runs under
-- the ordinary mask, so that the timeout of each of its requests still
-- works, which a second signal would otherwise interrupt in its first wait
-- for an answer.
--
-- An exit that no signal began ignores them too, with 'ignoreSignals', from
-- the moment its finals begin.
--
-- 'interruptible' is the common case of a program whose action owes no
-- record of the signal: the action ends on the first signal, and the
-- program exits with 'interruptionExitCode'.
--
-- The handlers are POSIX signal handlers, so the package builds on a POSIX
-- system only.
module IDM.Navigator.Signals
  ( Interruption (..),
    interruptionExitCode,
    interruptOnSignals,
    interruptible,
    firstLimit,
    ignoreSignals,
    signalName,
  )
where

import Control.Concurrent (ThreadId, myThreadId, throwTo)
import Control.Exception (Exception (..), SomeException, asyncExceptionFromException, asyncExceptionToException, handle, try)
import Control.Monad (void, when)
import Data.IORef (atomicModifyIORef', newIORef)
import Data.Time (NominalDiffTime)
import IDM.Navigator.Duration (timeoutAfter)
import System.Exit (ExitCode (..), exitWith)
import System.Posix.Signals (Handler (..), Signal, installHandler, sigHUP, sigINT, sigTERM)

-- | The signal that interrupted a program: what 'interruptOnSignals'
-- throws to it. It is asynchronous, as GHC's own for SIGINT is, so a
-- handler that passes over asynchronous exceptions passes over it too.
newtype Interruption = Interruption Signal
  deriving (Show, Eq)

instance Exception Interruption where
  toException = asyncExceptionToException
  fromException = asyncExceptionFromException

-- | The status a shell gives a process the signal ended, 128 and its
-- number, so that the program's caller sees the signal.
interruptionExitCode :: Interruption -> ExitCode
interruptionExitCode (Interruption signal) = ExitFailure (128 + fromIntegral signal)

-- | Handle SIGINT, SIGTERM and SIGHUP in place of GHC's handler for SIGINT
-- and the system's for the other two. On the first of them: ignore all
-- three from then on, run the action with the signal, and throw an
-- 'Interruption' to the thread.
interruptOnSignals ::
  -- | run once, on the first signal, as where a program records its exit;
  -- what it throws is passed over, and it is stopped after 'firstLimit', so
  -- that the interruption goes out also where it fails, as where stdout is
  -- a pipe whose reader the same SIGINT ended, or waits
  (Signal -> IO ()) ->
  -- | the thread the 'Interruption' is thrown to, the one whose exit writes
  -- the finals
  ThreadId ->
  IO ()
interruptOnSignals first thread = do
  fired <- newIORef False
  let once signal = do
        isFirst <- atomicModifyIORef' fired (\f -> (True, not f))
        when isFirst $ do
          ignoreSignals
          void (try (timeoutAfter firstLimit (first signal)) :: IO (Either SomeException (Maybe ())))
          throwTo thread (Interruption signal)
  mapM_ (\signal -> void (installHandler signal (Catch (once signal)) Nothing)) signals

-- | Run the action in the calling thread, the program's main thread, with
-- 'interruptOnSignals' recording nothing; where a signal interrupts it, exit
-- with 'interruptionExitCode'. What the action brackets, such as a link,
-- is closed before the exit.
interruptible :: IO a -> IO a
interruptible action =
  handle (exitWith . interruptionExitCode) $ do
    myThreadId >>= interruptOnSignals (const (pure ()))
    action

-- | How long the action on the first signal may run before the
-- interruption goes out without it.
firstLimit :: NominalDiffTime
firstLimit = 1

-- | Ignore SIGINT, SIGTERM and SIGHUP from now on.
ignoreSignals :: IO ()
ignoreSignals = mapM_ (\signal -> void (installHandler signal Ignore Nothing)) signals

-- | The name a person and a capture give a signal: @SIGTERM@.
signalName :: Signal -> String
signalName signal
  | signal == sigINT = "SIGINT"
  | signal == sigTERM = "SIGTERM"
  | signal == sigHUP = "SIGHUP"
  | otherwise = show signal

signals :: [Signal]
signals = [sigINT, sigTERM, sigHUP]
