{-# LANGUAGE TemplateHaskell #-}

-- |
-- Module      :  IDM.Navigator.Named
-- Description :  The registers the package reads by name, and the notices it names
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- Each register here is taken from the table when the library is compiled,
-- so that a table without it, or where a read may not ask it, fails the
-- build rather than a lookup at run time.
module IDM.Navigator.Named
  ( -- * The software
    softwareMajor,
    softwareMinor,
    softwarePatch,

    -- * Notices
    alarmCodes,
    NoticeCode (..),
    centralUnitLost,

    -- * What a schedule observes
    compressor1Status,
    heatPumpElectricPower,
  )
where

import IDM.Modbus.TCP (Address (..))
import IDM.Navigator.Register (Register)
import IDM.Navigator.Target.Splice (readableOf)

-- | 522 @Softwareversion (Major)@. Major, minor and patch are each a
-- register of their own: asked for two, each refuses.
softwareMajor :: Register
softwareMajor = $$(readableOf (Address 522))

-- | 524 @Software Version (Minor)@
softwareMinor :: Register
softwareMinor = $$(readableOf (Address 524))

-- | 526 @Software Version (Patch)@
softwarePatch :: Register
softwarePatch = $$(readableOf (Address 526))

-- | 1950 to 1958, @Alarm Code 1@ to @5@, which hold the 'NoticeCode's of
-- the notices that stand.
alarmCodes :: [Register]
alarmCodes =
  [ $$(readableOf (Address 1950)),
    $$(readableOf (Address 1952)),
    $$(readableOf (Address 1954)),
    $$(readableOf (Address 1956)),
    $$(readableOf (Address 1958))
  ]

-- | The number of a notice, as an alarm code holds it and the web backend
-- names it @N2_…@; 0 in an alarm code that holds none.
newtype NoticeCode = NoticeCode Int
  deriving (Show, Eq)

-- | 20101 @N2_ZENOTCONN@, the notice of a display that has lost the central
-- unit.
centralUnitLost :: NoticeCode
centralUnitLost = NoticeCode 20101

-- | 1100 @Status Verdichter 1@: whether the compressor runs.
compressor1Status :: Register
compressor1Status = $$(readableOf (Address 1100))

-- | 4122 @Elektrische Gesamtleistung Wärmepumpe@, kW: the heat pump's draw.
heatPumpElectricPower :: Register
heatPumpElectricPower = $$(readableOf (Address 4122))
