{-# LANGUAGE DataKinds #-}

-- |
-- Module      :  WriteCore
-- Description :  Checks of the decision of a write, against a fake controller in State
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module WriteCore (writeCoreChecks) where

import Check (Check, expect)
import Control.Monad.Trans.State.Strict (State, modify, runState, state)
import qualified Data.ByteString as B
import IDM.Modbus.TCP.Internal (Address (..), Direction (..), Ending (..), ExceptionCode (..), Failure (..), ReadRequest (..), Registers (..), Write (..), registerPair, singleRegister)
import IDM.Navigator.Register
import IDM.Navigator.Write.Core
import Support (register)

-- | The checks of a write against the fake.
writeCoreChecks :: [Check]
writeCoreChecks =
  [ ( "an EEPROM write sends nothing to a register that holds the value already",
      expect
        (writeAgainst [Right (B.pack [0, 46])] [] SEepromCycle (register 1032) (Count 46))
        (Unchanged, [ReadOf (ReadRequest (Address 1032) singleRegister)])
    ),
    ( "an EEPROM write of -0.0 sends nothing to a FLOAT that holds 0",
      -- the decision is the same over any register; 74 is a FLOAT with no range
      expect
        (writeAgainst [Right (B.pack [0, 0, 0, 0])] [] SEepromCycle (register 74) (Real (-0.0)))
        (Unchanged, [ReadOf (ReadRequest (Address 74) registerPair)])
    ),
    ( "an EEPROM write that changes the value reads, writes and reads back, pausing between",
      expect
        (writeAgainst [Right (B.pack [0, 45]), Right (B.pack [0, 46])] [Right ()] SEepromCycle (register 1032) (Count 46))
        ( Sent Confirmed,
          [ ReadOf (ReadRequest (Address 1032) singleRegister),
            Pause,
            WriteOf (Write (Address 1032) (One 46)),
            Pause,
            ReadOf (ReadRequest (Address 1032) singleRegister)
          ]
        )
    ),
    ( "an EEPROM write whose check fails sends nothing",
      expect
        (writeAgainst [Left (DeviceException ServerDeviceFailure)] [] SEepromCycle (register 1032) (Count 46))
        (CheckFailed (DeviceException ServerDeviceFailure), [ReadOf (ReadRequest (Address 1032) singleRegister)])
    ),
    ( "a volatile write is sent without a check, and read back",
      expect
        (writeAgainst [Right (B.pack [0, 0, 0x40, 0x40])] [Right ()] SFree (register 74) (Real 3.0))
        ( Sent Confirmed,
          [WriteOf (Write (Address 74) (Two 0 0x4040)), Pause, ReadOf (ReadRequest (Address 74) registerPair)]
        )
    ),
    ( "a read-back tells another value from a failure",
      do
        expect
          (fst (writeAgainst [Right (B.pack [0, 0, 0x40, 0])] [Right ()] SFree (register 74) (Real 3.0)))
          (Sent (DidNotStick (B.pack [0, 0, 0x40, 0])))
        expect
          (fst (writeAgainst [Left (Ended NoAnswer)] [Right ()] SFree (register 74) (Real 3.0)))
          (Sent (ReadBackFailed (Ended NoAnswer)))
    ),
    ( "a write that fails is not read back",
      expect
        (writeAgainst [] [Left (Ended NoAnswer)] SFree (register 74) (Real 3.0))
        (Failed (Ended NoAnswer), [WriteOf (Write (Address 74) (Two 0 0x4040))])
    ),
    ( "a write-only register is not read back",
      expect
        (writeAgainst [] [Right ()] SFree (register 1650) (Real 21.5))
        (Sent Unconfirmed, [WriteOf (Write (Address 1650) (Two 0 0x41AC))])
    ),
    ( "a value the register cannot hold sends nothing, not even a check",
      expect
        (writeAgainst [] [] SEepromCycle (register 1032) (Count 20))
        (Refused (OutOfRange (Range 35 95) 20), [])
    )
  ]

-- | A request a write made of the fake.
data Request
  = ReadOf ReadRequest
  | WriteOf Write
  | Pause
  deriving (Show, Eq)

-- | A controller that answers each read and each write with the next of its
-- answers, and does not answer once they run out.
data Fake = Fake
  { fakeReads :: [Either (Failure 'Reading) B.ByteString],
    fakeWrites :: [Either (Failure 'Writing) ()],
    -- | latest first
    fakeLog :: [Request]
  }

-- | What a write came to against the fake, and the requests it made.
writeAgainst :: [Either (Failure 'Reading) B.ByteString] -> [Either (Failure 'Writing) ()] -> SCost c -> Register -> Value -> (Outcome c, [Request])
writeAgainst readAnswers writeAnswers cost reg v =
  reverse . fakeLog <$> runState (writeWith fake cost reg v) (Fake readAnswers writeAnswers [])
  where
    fake :: Requests (State Fake)
    fake =
      Requests
        { requestRead = \rq -> logged (ReadOf rq) >> state (next fakeReads (\rs f -> f {fakeReads = rs})),
          requestWrite = \w -> logged (WriteOf w) >> state (next fakeWrites (\ws f -> f {fakeWrites = ws})),
          requestPause = logged Pause
        }
    logged r = modify (\f -> f {fakeLog = r : fakeLog f})
    next :: (Fake -> [Either (Failure d) a]) -> ([Either (Failure d) a] -> Fake -> Fake) -> Fake -> (Either (Failure d) a, Fake)
    next answers rest f = case answers f of
      a : as -> (a, rest as f)
      [] -> (Left (Ended NoAnswer), f)
