{-# LANGUAGE DataKinds #-}
{-# LANGUAGE DeriveLift #-}
{-# LANGUAGE GADTs #-}
{-# LANGUAGE KindSignatures #-}
{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE StandaloneDeriving #-}

-- |
-- Module      :  IDM.Modbus.TCP.Internal
-- Description :  Modbus TCP framing, as much of it as an iDM Navigator uses
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The request/response framing for the two read function codes and the two
-- write function codes a Navigator answers, and nothing else of the
-- specification. "IDM.Modbus.TCP" is the part a consumer may reach.
module IDM.Modbus.TCP.Internal
  ( Connection,
    Host (..),
    Port (..),
    UnitId (..),
    Patience (..),
    defaultPatience,
    withConnection,
    connect,
    openFirst,
    disconnect,
    idleTime,
    endedWith,
    FunctionCode (..),
    Address (..),
    addressOf,
    Quantity,
    quantity,
    quantityCount,
    singleRegister,
    registerPair,
    ExceptionCode (..),
    exceptionCode,
    exceptionByte,
    Direction (..),
    Failure (..),
    failureEnding,
    BadAnswer (..),
    Ending (..),
    TransactionId (..),
    ReadRequest (..),
    readRegisters,
    parseResponse,
    Registers (..),
    Write (..),
    writeRegisters,
    parseWriteResponse,
  )
where

import Control.Applicative ((<|>))
import Control.Exception (IOException, bracket, bracketOnError, onException, try)
import Data.Bits (toIntegralSized, (.&.), (.|.))
import qualified Data.ByteString as B
import Data.IORef (IORef, atomicModifyIORef', newIORef, readIORef, writeIORef)
import Data.Time (NominalDiffTime)
import Data.Word (Word16, Word8)
import IDM.Navigator.Duration (Instant, delayFor, diffInstant, monotonicNow, pausedAfter, timeoutAfter)
import Language.Haskell.TH.Syntax (Lift)
import qualified Network.Socket as N
import qualified Network.Socket.ByteString as NB

-- | A host name or a numeric address, as the resolver takes it. A name is
-- resolved outside the 'Patience'.
newtype Host = Host String
  deriving (Show, Eq)

-- | A TCP port; 'IDM.Navigator.Client.navigatorPort' for Modbus.
newtype Port = Port Int
  deriving (Show, Eq)

-- | Modbus unit identifier. A Navigator answers on 1 and ignores the field
-- otherwise, but sending the documented value costs nothing.
newtype UnitId = UnitId Word8
  deriving (Show, Eq)

-- | How long connecting, or one request, may take. A stalled Navigator does not
-- signal at all, and the socket has no timeout of its own.
newtype Patience = Patience {patienceLimit :: NominalDiffTime}
  deriving (Show, Eq)

defaultPatience :: Patience
defaultPatience = Patience 5

-- | The address of a register, the number the parameter list prints and the
-- request carries as it is, with no offset: 74 is sent as 74.
newtype Address = Address Word16
  deriving (Show, Eq, Ord, Lift)

-- | The address a number is, 0 to 65535.
addressOf :: Integer -> Maybe Address
addressOf n = Address <$> toIntegralSized n

-- | Number of 16-bit registers to read.
newtype Quantity = Quantity {quantityCount :: Word16}
  deriving (Show, Eq)

-- | A quantity Modbus allows a read to ask for, 1 to 125.
quantity :: Word16 -> Maybe Quantity
quantity n
  | n >= 1 && n <= 125 = Just (Quantity n)
  | otherwise = Nothing

singleRegister :: Quantity
singleRegister = Quantity 1

registerPair :: Quantity
registerPair = Quantity 2

-- | The two read function codes. The Navigator serves the same address space
-- under both, so the choice is ours; 'ReadHoldingRegisters' is the default,
-- the registers writes go to.
data FunctionCode
  = ReadHoldingRegisters
  | ReadInputRegisters
  deriving (Show, Eq)

functionCodeByte :: FunctionCode -> Word8
functionCodeByte ReadHoldingRegisters = 3
functionCodeByte ReadInputRegisters = 4

-- | Modbus exception code as returned by the device.
data ExceptionCode
  = IllegalFunction
  | IllegalDataAddress
  | IllegalDataValue
  | ServerDeviceFailure
  | OtherException Word8
  deriving (Show, Eq)

-- | The exception a device answered with, by its number.
exceptionCode :: Word8 -> ExceptionCode
exceptionCode 1 = IllegalFunction
exceptionCode 2 = IllegalDataAddress
exceptionCode 3 = IllegalDataValue
exceptionCode 4 = ServerDeviceFailure
exceptionCode n = OtherException n

-- | The inverse of 'exceptionCode'. The manual and the community name these codes by number, so a
-- record of what a machine answered gives the number.
exceptionByte :: ExceptionCode -> Word8
exceptionByte IllegalFunction = 1
exceptionByte IllegalDataAddress = 2
exceptionByte IllegalDataValue = 3
exceptionByte ServerDeviceFailure = 4
exceptionByte (OtherException n) = n

-- | Which way a request goes, the index of its 'Failure'.
data Direction
  = -- | 'readRegisters'
    Reading
  | -- | 'writeRegisters'
    Writing
  deriving (Show, Eq)

-- | Why a read did not produce registers, indexed by 'Reading', or a write
-- was not acknowledged, indexed by 'Writing': the connection ended, before
-- the request or with it, or the device answered otherwise than the
-- request asks.
data Failure (d :: Direction)
  = -- | sent; this request ended the connection
    Ended Ending
  | -- | not sent: the connection had ended
    Unsent Ending
  | -- | the device answered, and the connection goes on
    BadAnswer (BadAnswer d)
  deriving (Show, Eq)

-- | Why the connection ended, where the failure ended it or found it ended.
failureEnding :: Failure d -> Maybe Ending
failureEnding f = case f of
  Ended e -> Just e
  Unsent e -> Just e
  BadAnswer _ -> Nothing

-- | An answer that is not the one a read, indexed by 'Reading', or a write,
-- indexed by 'Writing', asks for, and leaves the stream in step. One only
-- a read or only a write can meet is of its type alone, so that a caller
-- of the other cannot match on it. 'DeviceException' is the ordinary case
-- on a Navigator: an address belonging to hardware that is not fitted
-- answers 'IllegalDataAddress'.
data BadAnswer (d :: Direction) where
  -- | the device refused the request
  DeviceException :: ExceptionCode -> BadAnswer d
  -- | an answer that ends before what its request needs, with the number
  -- of bytes it holds there: 0 for a frame that ends after its function
  -- code, with neither a byte count nor an exception code
  ShortResponse :: Int -> BadAnswer d
  -- | the function code answered, where it is not the request's, nor the
  -- request's with bit 7 set, a refusal
  UnexpectedFunctionCode :: Word8 -> BadAnswer d
  -- | the unit that answered, where it is not the one asked
  UnexpectedUnit :: UnitId -> BadAnswer d
  -- | a read answered with another number of registers than asked: the
  -- bytes it carries
  UnexpectedCount :: Int -> BadAnswer 'Reading
  -- | a write acknowledged with another address, value or quantity than
  -- was sent, as received
  UnexpectedEcho :: B.ByteString -> BadAnswer 'Writing

deriving instance Show (BadAnswer d)

deriving instance Eq (BadAnswer d)

-- | Why a connection ended. Each leaves the stream out of step, or gone: an
-- answer still on its way would be taken for the answer to the next request.
data Ending
  = -- | no answer in time
    NoAnswer
  | -- | the answer belongs to another request
    UnexpectedTransaction TransactionId
  | -- | a frame that is no Modbus TCP answer, as received: its length field,
    -- or a read's byte count, disagrees with its length, or its protocol
    -- identifier is not 0. Its length cut it from the stream, so the stream
    -- cannot be trusted to be in step after it.
    Malformed B.ByteString
  | -- | the device closed the connection
    ConnectionClosed
  | -- | the socket failed
    Lost String
  | -- | an exception interrupted the request, which may have gone out, before
    -- its answer was read; the exception goes on to the caller, so no
    -- 'Failure' carries this, but every later request fails 'Unsent' with it
    Abandoned
  | -- | 'disconnect' closed it, where no request had ended it; nothing was
    -- sent after
    Closed
  deriving (Show, Eq)

-- | What pairs an answer with its request.
newtype TransactionId = TransactionId Word16
  deriving (Show, Eq)

data Connection = Connection
  { connectionSocket :: N.Socket,
    connectionUnitId :: UnitId,
    connectionPatience :: Patience,
    -- | how long a request waits after its answer before it returns
    connectionPause :: NominalDiffTime,
    connectionNextTransaction :: IORef Word16,
    -- | why the connection ended, if it has
    connectionEnded :: IORef (Maybe Ending),
    -- | when the last answer arrived, or the connection opened, on the
    -- monotonic clock
    connectionLastAnswer :: IORef Instant
  }

-- | Open a connection, run an action, close it again.
--
-- One connection reused for many reads is deliberate: the Navigator is slow to
-- accept sockets and has been reported to stall when hammered.
withConnection :: Patience -> NominalDiffTime -> Host -> Port -> UnitId -> (Connection -> IO a) -> IO a
withConnection patience pause host port unit = bracket (connect patience pause host port unit) disconnect

-- | Open a connection, or throw an 'IOException', also when it takes longer
-- than the patience. Each request it sends waits the pause given after its
-- answer, or after the failure or the exception that ended the connection,
-- before it returns or the exception goes on, so that whatever is sent
-- next, on it or on a connection opened after it, goes out a pause later
-- (@doc\/modbus.md@).
--
-- Each address the host resolves to is tried in turn, by 'openFirst', all
-- within the one patience: an address that refuses passes on to the next at
-- once, one that does not answer at all spends what is left of it.
--
-- The patience does not bound resolving a name: 'N.getAddrInfo' is a safe
-- foreign call, which 'System.Timeout.timeout' cannot interrupt, so a
-- resolver that hangs holds 'connect' until it returns. A numeric address
-- needs no resolver.
connect :: Patience -> NominalDiffTime -> Host -> Port -> UnitId -> IO Connection
connect patience pause (Host host) (Port port) unit = do
  opened <-
    timeoutAfter (patienceLimit patience) $
      N.getAddrInfo (Just hints) (Just host) (Just (show port)) >>= openFirst host
  case opened of
    Nothing -> ioError (userError ("connecting to " <> host <> " timed out"))
    Just sock -> Connection sock unit patience pause <$> newIORef 1 <*> newIORef Nothing <*> (monotonicNow >>= newIORef)
  where
    hints = N.defaultHints {N.addrSocketType = N.Stream}

-- | A socket connected to the first of these addresses that accepts one,
-- tried in turn, or the 'IOException' of the last. The host names them
-- where there are none.
openFirst :: String -> [N.AddrInfo] -> IO N.Socket
openFirst host addrs = case addrs of
  [] -> ioError (userError ("cannot resolve " <> host))
  [addr] -> attempt addr
  addr : rest -> try (attempt addr) >>= either (\e -> const (openFirst host rest) (e :: IOException)) pure
  where
    attempt addr =
      bracketOnError
        (N.socket (N.addrFamily addr) (N.addrSocketType addr) (N.addrProtocol addr))
        N.close
        (\sock -> sock <$ N.connect sock (N.addrAddress addr))

-- | Close the connection. Every later request on it fails 'Unsent', with
-- the reason it ended, or 'Closed' where it had not.
disconnect :: Connection -> IO ()
disconnect conn = do
  atomicModifyIORef' (connectionEnded conn) (\e -> (e <|> Just Closed, ()))
  N.close (connectionSocket conn)

-- | The time since the last answer arrived, or, where none has, since the
-- connection opened. A Navigator closes a connection idle for some seconds
-- (@doc\/modbus.md@), and a request after that fails.
idleTime :: Connection -> IO NominalDiffTime
idleTime conn = diffInstant <$> monotonicNow <*> readIORef (connectionLastAnswer conn)

-- | Why the connection ended, if it has: a request's failure, an exception
-- that interrupted one, or 'disconnect'.
endedWith :: Connection -> IO (Maybe Ending)
endedWith = readIORef . connectionEnded

-- | What a read asks for, by either 'FunctionCode', which a session holds
-- rather than each read.
data ReadRequest = ReadRequest
  { readAddress :: Address,
    -- | how many consecutive registers, from the address
    readQuantity :: Quantity
  }
  deriving (Show, Eq)

-- | Read consecutive registers, returning their raw bytes in wire order.
-- Interpreting them is not this module's business.
--
-- A request that ends the connection closes its socket, and every later
-- request on it fails unsent; 'disconnect' may still be called.
readRegisters ::
  Connection ->
  FunctionCode ->
  ReadRequest ->
  IO (Either (Failure 'Reading) B.ByteString)
readRegisters conn fc (ReadRequest (Address addr) q@(Quantity n)) =
  transact conn pdu (\tid -> parseResponse tid (connectionUnitId conn) fc q)
  where
    pdu = B.pack [functionCodeByte fc] <> word16BE addr <> word16BE n

-- | What a write sends, as the Navigator's own examples send it: one
-- register or two, which is as wide as its datatypes go.
data Registers
  = -- | function code 6
    One Word16
  | -- | function code 16; the register at the address, then the one after it
    Two Word16 Word16
  deriving (Show, Eq)

data Write = Write
  { writeAddress :: Address,
    writeValues :: Registers
  }
  deriving (Show, Eq)

-- | Send a write and wait for the device to acknowledge it.
--
-- A write that ends the connection may have reached the device, and taken
-- effect, before the answer was lost.
writeRegisters :: Connection -> Write -> IO (Either (Failure 'Writing) ())
writeRegisters conn w = transact conn (writePdu w) (\tid -> parseWriteResponse tid (connectionUnitId conn) w)

writePdu :: Write -> B.ByteString
writePdu (Write (Address addr) rs) = case rs of
  One v -> B.pack [6] <> word16BE addr <> word16BE v
  Two v w -> B.pack [16] <> word16BE addr <> word16BE 2 <> B.pack [4] <> word16BE v <> word16BE w

-- | Read a frame as the acknowledgement of this write: the device echoes the
-- address and the value, or the address and the quantity.
parseWriteResponse :: TransactionId -> UnitId -> Write -> B.ByteString -> Either (Failure 'Writing) ()
parseWriteResponse expected unit w frame = do
  body <- frameBody expected unit fc frame
  if body == echo then Right () else Left (BadAnswer (UnexpectedEcho body))
  where
    Address addr = writeAddress w
    (fc, echo) = case writeValues w of
      One v -> (6, word16BE addr <> word16BE v)
      Two _ _ -> (16, word16BE addr <> word16BE 2)

-- | Send a PDU, parse its answer, and wait the connection's pause. A
-- failure that leaves the stream out of step ends the connection, and so
-- does an exception, an asynchronous one among them, that arrives before
-- the answer was read: it ends it as 'Abandoned', and goes on after the
-- pause, since the request may have gone out. No exception cuts the pause
-- short ('pausedAfter'). A request not sent, 'Unsent', does not wait.
transact ::
  Connection ->
  B.ByteString ->
  (TransactionId -> B.ByteString -> Either (Failure d) a) ->
  IO (Either (Failure d) a)
transact conn pdu parse =
  readIORef (connectionEnded conn) >>= \case
    Just e -> pure (Left (Unsent e))
    Nothing -> pausedAfter delayFor (connectionPause conn) $ do
      tid <- nextTransaction conn
      let adu =
            word16BE tid
              <> word16BE 0 -- protocol identifier
              <> word16BE (fromIntegral (B.length pdu + 1))
              <> B.pack [unUnitId (connectionUnitId conn)]
              <> pdu
      received <-
        exchange conn adu
          `onException` (writeIORef (connectionEnded conn) (Just Abandoned) >> disconnect conn)
      either (const (pure ())) (const (monotonicNow >>= writeIORef (connectionLastAnswer conn))) received
      let result = either (Left . Ended) (parse (TransactionId tid)) received
      case result of
        Left (Ended e) -> do
          writeIORef (connectionEnded conn) (Just e)
          disconnect conn
        _ -> pure ()
      pure result
  where
    unUnitId (UnitId u) = u

-- | Send a request and receive a frame, header and body.
exchange :: Connection -> B.ByteString -> IO (Either Ending B.ByteString)
exchange conn adu = do
  r <- try (timeoutAfter (patienceLimit (connectionPatience conn)) (NB.sendAll (connectionSocket conn) adu >> receive))
  pure $ case r of
    Left e -> Left (Lost (show (e :: IOException)))
    Right Nothing -> Left NoAnswer
    Right (Just frame) -> frame
  where
    receive =
      recvExactly conn headerLength >>= \case
        Nothing -> pure (Left ConnectionClosed)
        Just h
          -- 'parseResponse' refuses a length out of bounds
          | len < 2 || len > maxLength -> pure (Right h)
          | otherwise -> maybe (Left ConnectionClosed) (Right . (h <>)) <$> recvExactly conn (len - 2)
          where
            len = lengthField h

-- | Read a frame, header and body, as the answer to the request with this
-- transaction id, to this unit, and with this function code.
parseResponse :: TransactionId -> UnitId -> FunctionCode -> Quantity -> B.ByteString -> Either (Failure 'Reading) B.ByteString
parseResponse expected unit fc (Quantity n) frame =
  frameBody expected unit (functionCodeByte fc) frame >>= \body -> case B.uncons body of
    Just (count, payload)
      | fromIntegral count /= B.length payload -> Left (Ended (Malformed frame))
      | fromIntegral count /= 2 * n -> Left (BadAnswer (UnexpectedCount (fromIntegral count)))
      | otherwise -> Right payload
    Nothing -> Left (BadAnswer (ShortResponse 0))

-- | The PDU after the function code of a frame answering the request with
-- this transaction id, to this unit, and with this function code.
frameBody :: TransactionId -> UnitId -> Word8 -> B.ByteString -> Either (Failure d) B.ByteString
frameBody expected unit fc frame
  | B.length frame < headerLength
      || B.length frame /= headerLength - 2 + lengthField frame
      || lengthField frame > maxLength
      || protocol /= 0 =
      Left (Ended (Malformed frame))
  | answered /= expected = Left (Ended (UnexpectedTransaction answered))
  | answeredBy /= unit = Left (BadAnswer (UnexpectedUnit answeredBy))
  | returned == fc .|. 0x80 = case B.uncons body of
      Just (c, _) -> Left (BadAnswer (DeviceException (exceptionCode c)))
      Nothing -> Left (BadAnswer (ShortResponse 0))
  | returned /= fc = Left (BadAnswer (UnexpectedFunctionCode returned))
  | otherwise = Right body
  where
    answered = TransactionId (beWord16 (B.take 2 frame))
    protocol = beWord16 (B.take 2 (B.drop 2 frame))
    answeredBy = UnitId (B.index frame 6)
    returned = B.index frame 7
    body = B.drop headerLength frame

-- | The MBAP header and the function code.
headerLength :: Int
headerLength = 8

-- | The length field counts the unit id and the PDU, which Modbus limits to 253
-- bytes.
maxLength :: Int
maxLength = 254

lengthField :: B.ByteString -> Int
lengthField = fromIntegral . beWord16 . B.take 2 . B.drop 4

nextTransaction :: Connection -> IO Word16
nextTransaction conn =
  atomicModifyIORef' (connectionNextTransaction conn) $ \t ->
    (if t == maxBound then 1 else t + 1, t)

recvExactly :: Connection -> Int -> IO (Maybe B.ByteString)
recvExactly conn n = go B.empty
  where
    go acc
      | B.length acc >= n = pure (Just acc)
      | otherwise = do
          chunk <- NB.recv (connectionSocket conn) (n - B.length acc)
          if B.null chunk then pure Nothing else go (acc <> chunk)

word16BE :: Word16 -> B.ByteString
word16BE w = B.pack [fromIntegral (w `div` 256), fromIntegral (w .&. 0xFF)]

beWord16 :: B.ByteString -> Word16
beWord16 bs = case B.unpack bs of
  [hi, lo] -> fromIntegral hi * 256 + fromIntegral lo
  _ -> 0
