-- |
-- Module      :  IDM.Modbus.TCP
-- Description :  The vocabulary of Modbus TCP, without a way to connect, read or write
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- What a consumer of the package may reach of "IDM.Modbus.TCP.Internal":
-- the names a request and its failure are given in, and no connection. A
-- read goes only through a link, on a session that reads the controller's
-- software when it opens, and a write only through a target and the guard
-- of "IDM.Navigator.Write".
--
-- 'Failure', 'failureEnding', 'BadAnswer' and 'Ending' share their names,
-- and those of most of their constructors, with the web channel's,
-- "IDM.Navigator.Web.Session": import one of the two qualified where both
-- are in scope.
module IDM.Modbus.TCP
  ( Host (..),
    Port (..),
    UnitId (..),
    Patience (..),
    defaultPatience,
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
    Registers (..),
  )
where

import IDM.Modbus.TCP.Internal
