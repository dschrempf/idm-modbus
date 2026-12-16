-- |
-- Module      :  IDM.Navigator.Writability
-- Description :  Whether a session may write
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- A module of its own, which the library re-exports, so that both channels,
-- the hold's decisions and a consumer reach it by one name.
-- "IDM.Navigator.Software" reads it from a channel's @viewWritable@.
module IDM.Navigator.Writability
  ( Writability (..),
  )
where

-- | Whether a session may write: whether it gives the channel's
-- @Writable@, which it does only on the software the table describes.
data Writability = CanWrite | CannotWrite
  deriving (Show, Eq)
