-- |
-- Module      :  IDM.Navigator.Schedule.Control
-- Description :  The socket a running idm-drive takes a change of phases on, and its client
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- A Unix domain socket, which only its owner may open: the file's mode is
-- the access control. A client sends its message, a TOML document of the
-- key @phase@ ('phaseDocument'), shuts down its side, and reads the
-- 'Reply': a first line @accepted@ or @refused@, and the reply's text after
-- it. What the message means is the server's handler's business.
module IDM.Navigator.Schedule.Control
  ( -- * The server
    withControl,
    PathTaken (..),
    messageLimit,
    Reply (..),

    -- * The client
    steerControl,
    phaseDocument,
  )
where

import Control.Concurrent.Async (withAsync)
import Control.Exception (Exception, IOException, SomeAsyncException, SomeException, bracket, catch, finally, fromException, throwIO, toException, try)
import Control.Monad (forever, when)
import qualified Data.ByteString as B
import Data.List (find)
import Data.List.NonEmpty (NonEmpty)
import qualified Data.List.NonEmpty as NE
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import Data.Time (NominalDiffTime)
import Foreign.C.Error (Errno (..), eADDRINUSE)
import GHC.IO.Exception (IOException (..))
import IDM.Navigator.Duration (timeoutAfter)
import Network.Socket (Family (AF_UNIX), ShutdownCmd (ShutdownSend), SockAddr (SockAddrUnix), Socket, SocketType (Stream), accept, close, connect, defaultProtocol, listen, shutdown, socket)
import Network.Socket.Address (bind)
import Network.Socket.ByteString (recv, sendAll)
import System.Posix.Files (removeLink, setFileCreationMask)

-- | What the handler answers a message with.
data Reply
  = -- | the message took effect, or will
    Took T.Text
  | -- | it did not, and why
    Refused T.Text
  deriving (Show, Eq)

-- | What 'withControl' throws where its path exists.
newtype PathTaken = PathTaken FilePath
  deriving (Show)

instance Exception PathTaken

-- | The longest message the server reads, in bytes; a longer one is refused
-- without the handler.
messageLimit :: Int
messageLimit = 16384

-- | How long a client has to send its message, and the server to answer.
patience :: NominalDiffTime
patience = 10

-- | Listen on a socket at the path while the action runs, and answer each
-- message by the handler, one at a time, in the order they came. The
-- socket's file has mode 0600, and is removed when the action ends. Fails
-- before the action, by 'PathTaken', where the path exists, as after a drive killed by
-- SIGKILL: removing the file of a socket another drive listens on would
-- take its control away. The bind itself refuses the path, so a drive
-- that binds it first, while another starts, makes the other fail by
-- 'PathTaken' too. It is the bind of "Network.Socket.Address", the
-- system's: that of "Network.Socket" connects to the socket at a path it
-- finds taken, which a listening drive would answer as a message, and
-- removes the file where nothing answers, a file of any kind.
--
-- It sets the process's file creation mask while it binds, so call it
-- before the threads that create files.
withControl :: FilePath -> (T.Text -> IO Reply) -> IO a -> IO a
withControl path handler action = bracket listening closing (\s -> withAsync (serve s) (const action))
  where
    listening = do
      s <- socket AF_UNIX Stream defaultProtocol
      old <- setFileCreationMask 0o177
      (bind s (SockAddrUnix path) `finally` setFileCreationMask old) `catchIO` (\e -> close s >> throwIO (taken e))
      listen s 4
      pure s
    -- the system's bind of a Unix socket fails so wherever the path
    -- exists, as a file of any kind or a dangling link
    taken e
      | fmap Errno (ioe_errno e) == Just eADDRINUSE = toException (PathTaken path)
      | otherwise = toException e
    closing s = close s `finally` (removeLink path `catchIO` const (pure ()))
    serve s = forever $ do
      (c, _) <- accept s
      answer c `finally` close c
    answer c =
      unlessAsync $ do
        message <- timeoutAfter patience (receiveUpTo (messageLimit + 1) c)
        reply <- case message of
          Nothing -> pure (Refused (T.pack ("no message within " <> show patience)))
          Just bytes
            | B.length bytes > messageLimit -> pure (Refused (T.pack ("longer than " <> show messageLimit <> " bytes")))
            | otherwise -> handler (TE.decodeUtf8Lenient bytes)
        _ <- timeoutAfter patience (sendAll c (TE.encodeUtf8 (render reply)))
        pure ()

-- | Run the action; an exception it throws, but for an asynchronous one,
-- ends only it, so that the server answers the next message.
unlessAsync :: IO () -> IO ()
unlessAsync act = try act >>= either (\e -> when (isAsync e) (throwIO e)) pure
  where
    isAsync :: SomeException -> Bool
    isAsync e = case fromException e of
      Just a -> const True (a :: SomeAsyncException)
      Nothing -> False

catchIO :: IO a -> (IOException -> IO a) -> IO a
catchIO = catch

-- | A reply's first line, @accepted@ or @refused@, which 'steerControl'
-- reads back.
verdict :: Reply -> String
verdict r = case r of
  Took _ -> "accepted"
  Refused _ -> "refused"

-- | A reply's text, after its first line.
replyText :: Reply -> T.Text
replyText r = case r of
  Took t -> t
  Refused t -> t

render :: Reply -> T.Text
render r = T.pack (verdict r <> "\n") <> replyText r

-- | Read until the peer shuts down its side, or until more than the limit
-- came.
receiveUpTo :: Int -> Socket -> IO B.ByteString
receiveUpTo limit c = go []
  where
    go acc = do
      chunk <- recv c 4096
      let acc' = chunk : acc
          got = B.concat (reverse acc')
      if B.null chunk || B.length got >= limit then pure got else go acc'

-- | Send the message to the socket at the path, and read the reply. Throws
-- where nothing listens there, and where the reply does not come within
-- 10 s or is not one.
steerControl :: FilePath -> T.Text -> IO Reply
steerControl path message =
  bracket (socket AF_UNIX Stream defaultProtocol) close $ \s -> do
    connect s (SockAddrUnix path)
    answered <- timeoutAfter patience $ do
      sendAll s (TE.encodeUtf8 message)
      shutdown s ShutdownSend
      receiveUpTo maxBound s
    bytes <- maybe (throwIO (userError (path <> ": no reply within " <> show patience))) pure answered
    let (first, rest) = T.breakOn (T.pack "\n") (TE.decodeUtf8Lenient bytes)
        text = T.drop 1 rest
    case find ((== T.unpack first) . verdict) [Took text, Refused text] of
      Just reply -> pure reply
      Nothing -> throwIO (userError (path <> ": not a reply: " <> show bytes))

-- | The document of these phases, each the keys of an inline table as a
-- phase of a schedule states them, such as @surplus = 1.0, until = "stop"@.
phaseDocument :: NonEmpty T.Text -> T.Text
phaseDocument ps =
  T.pack "phase = [" <> T.intercalate (T.pack ", ") [T.pack "{" <> p <> T.pack "}" | p <- NE.toList ps] <> T.pack "]\n"
