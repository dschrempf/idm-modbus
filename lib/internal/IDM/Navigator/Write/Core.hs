{-# LANGUAGE DataKinds #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE KindSignatures #-}
{-# LANGUAGE ScopedTypeVariables #-}
{-# LANGUAGE StandaloneDeriving #-}

-- |
-- Module      :  IDM.Navigator.Write.Core
-- Description :  What a write sends, and what it came to, on a session and apart from the socket
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- 'writeWith' writes any register it is given, at the cost it is given,
-- and 'write' applies it to a target on a session's connection, so the
-- package does not expose either: a program writes through its link,
-- 'IDM.Navigator.Link.writeTo', and "IDM.Navigator.Write" says what a write
-- costs and what it came to.
--
-- 'writeWith' runs in any monad, so that the test suite runs it against a
-- fake controller in @State@.
module IDM.Navigator.Write.Core
  ( Outcome (..),
    Confirmation (..),
    Requests (..),
    writeWith,
    write,
  )
where

import qualified Data.ByteString as B
import IDM.Modbus.TCP.Internal
import IDM.Navigator.Client (Writable, writableSession)
import IDM.Navigator.Client.Internal (Session (..), readRaw)
import IDM.Navigator.Register
import IDM.Navigator.Target (Target, targetCost, targetRegister)

-- | What a write came to, by what it costs.
data Outcome (c :: Cost) where
  -- | the register held the value already; nothing was sent
  Unchanged :: Outcome 'EepromCycle
  -- | the write was acknowledged; at 'EepromCycle, one cycle was spent
  Sent :: Confirmation -> Outcome c
  -- | the value does not encode; nothing was sent
  Refused :: Refusal -> Outcome c
  -- | the read before an EEPROM write failed; nothing was sent
  CheckFailed :: Failure 'Reading -> Outcome 'EepromCycle
  -- | the write failed. Unless the failure is 'Unsent', the request went
  -- out, and may have taken effect.
  Failed :: Failure 'Writing -> Outcome c

deriving instance Show (Outcome c)

deriving instance Eq (Outcome c)

-- | What the register read after an acknowledged write.
data Confirmation
  = -- | the value written
    Confirmed
  | -- | another value, its bytes in wire order
    DidNotStick B.ByteString
  | -- | a write-only register, not read back
    Unconfirmed
  | ReadBackFailed (Failure 'Reading)
  deriving (Show, Eq)

-- | The requests a write is made of; their connection paces them.
data Requests m = Requests
  { requestRead :: ReadRequest -> m (Either (Failure 'Reading) B.ByteString),
    requestWrite :: Write -> m (Either (Failure 'Writing) ())
  }

-- | Write a value to a register. At 'SEepromCycle, read it first, and send
-- nothing if it holds the value already. Read a readable register back.
writeWith :: forall m c. (Monad m) => Requests m -> SCost c -> Register -> Value -> m (Outcome c)
writeWith requests cost reg v = case encode reg v of
  Left r -> pure (Refused r)
  Right rs -> case cost of
    SFree -> send rs
    SEepromCycle ->
      readBack >>= \held -> case held of
        Left f -> pure (CheckFailed f)
        Right old
          | old == wire rs -> pure Unchanged
          | otherwise -> send rs
  where
    addr = registerAddress reg
    readBack = requestRead requests (registerRead reg)
    send :: Registers -> m (Outcome c)
    send rs =
      requestWrite requests (Write addr rs) >>= \sent -> case sent of
        Left f -> pure (Failed f)
        Right ()
          | isReadable (registerAccess reg) -> Sent . confirm (wire rs) <$> readBack
          | otherwise -> pure (Sent Unconfirmed)
    confirm bytes held = case held of
      Left f -> ReadBackFailed f
      Right now
        | now == bytes -> Confirmed
        | otherwise -> DidNotStick now

-- | Write a value to a target, on a session that read the software the table
-- describes. Its connection pauses after each of its requests, as after a
-- read's.
write :: Writable -> Target c -> Value -> IO (Outcome c)
write w target = writeWith requests (targetCost target) (targetRegister target)
  where
    s = writableSession w
    requests =
      Requests
        { requestRead = readRaw s,
          requestWrite = writeRegisters (sessionConnection s)
        }
