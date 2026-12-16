{-# LANGUAGE DataKinds #-}
{-# LANGUAGE LambdaCase #-}

-- |
-- Module      :  Capture
-- Description :  Checks of the lines the executables print, and of the fixtures of @tools/@
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
module Capture (captureChecks) where

import Capture.Fixtures
import Capture.Lines
import Capture.Log
import Capture.Tenacity
import Capture.Walk
import Check (Check)

-- | The checks of the lines the executables print, and of the fixtures of
-- @tools/@.
captureChecks :: IO [Check]
captureChecks = do
  logs <- logChecks
  fixtures <- fixtureChecks
  walks <- walkChecks
  tenacity <- tenacityChecks
  pure (lineChecks <> logs <> fixtures <> walks <> tenacity <> failureChecks)
