-- |
-- Module      :  IDM.Navigator.Web.Lock
-- Description :  The lock the holders of the installer level on a host share
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- The installer level is the controller's, one for every session, and a
-- leave ends it for all of them. So every holder of it on a host holds a
-- lock shared, one file per controller, and only the last holder, the one
-- that takes it exclusive as it exits, leaves the level. The lock is the
-- kernel's (@flock@), and a holder that dies loses it.
--
-- A program on another host, under another user whose @$XDG_RUNTIME_DIR@
-- differs, or a person at the display is not held back by it.
module IDM.Navigator.Web.Lock
  ( InstallerLock (..),
    installerLock,
    HoldLock (..),
    SharedExclusive (..),
    fileLock,
    asLastHolder,
  )
where

import IDM.Modbus.TCP (Host (..))
import System.Directory (createDirectoryIfMissing)
import System.Environment (lookupEnv)
import System.FileLock (SharedExclusive (..), lockFile, tryLockFile, unlockFile, withTryFileLock)
import System.FilePath (takeDirectory, (</>))

-- | The file the holders of the installer level of one controller lock. It
-- is never removed: a holder that opened it anew after a removal would lock
-- another file.
newtype InstallerLock = InstallerLock FilePath
  deriving (Show, Eq)

-- | The lock of the controller at the host given, in @$XDG_RUNTIME_DIR@;
-- 'Nothing' where that is not set, or empty.
installerLock :: Host -> IO (Maybe InstallerLock)
installerLock (Host h) = (>>= at) <$> lookupEnv "XDG_RUNTIME_DIR"
  where
    at d
      | null d = Nothing
      | otherwise = Just (InstallerLock (d </> "idm-modbus" </> ("installer-" <> h <> ".lock")))

-- | The requests of a lock, so that a hold runs on a fake.
data HoldLock m = HoldLock
  { -- | take the lock as given without waiting: the action that lets it go,
    -- or 'Nothing' where another holder keeps it from being taken so
    lockTry :: SharedExclusive -> m (Maybe (m ())),
    -- | take the lock shared, waiting while another holds it exclusive: the
    -- action that lets it go
    lockShared :: m (m ())
  }

-- | The lock of the file given, its directory created where it is missing.
fileLock :: InstallerLock -> HoldLock IO
fileLock (InstallerLock path) =
  HoldLock
    { lockTry = \mode -> prepared >> fmap unlockFile <$> tryLockFile path mode,
      lockShared = prepared >> unlockFile <$> lockFile path Shared
    }
  where
    prepared = createDirectoryIfMissing True (takeDirectory path)

-- | Run the action holding the lock exclusive, where no other holder holds
-- it; 'Nothing', and nothing run, otherwise. It never waits.
asLastHolder :: InstallerLock -> IO a -> IO (Maybe a)
asLastHolder (InstallerLock path) action = do
  createDirectoryIfMissing True (takeDirectory path)
  withTryFileLock path Exclusive (const action)
