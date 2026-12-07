-- |
-- Module      :  Check
-- Description :  What a check holds, and what it prints when it fails
-- Copyright   :  2026 Dominik Schrempf
-- License     :  BSD-3-Clause
--
-- A check is a name and an 'Outcome'. Several conditions of one check are
-- joined in 'Either''s monad, so that the first that fails is the one
-- printed: a @do@ block, 'sequence_', or 'mapM_' over a list of cases.
module Check
  ( Check,
    Outcome,
    expect,
    that,
    inCase,
    timedOut,
    runChecks,
  )
where

import Data.List (isInfixOf)

-- | Why a check failed, or that it held.
type Outcome = Either String ()

type Check = (String, Outcome)

-- | The value the code gave, then the value the check expects.
expect :: (Eq a, Show a) => a -> a -> Outcome
expect actual expected
  | actual == expected = Right ()
  | otherwise = Left ("expected " <> show expected <> "\n      got " <> show actual)

-- | A condition with no value worth printing; the text says what does not
-- hold.
that :: String -> Bool -> Outcome
that _ True = Right ()
that what False = Left what

-- | The outcome, its failure preceded by the case it failed in.
inCase :: String -> Outcome -> Outcome
inCase what = either (Left . ((what <> "\n") <>)) Right

-- | Checks against a listener that did not finish within their time limit.
timedOut :: Outcome
timedOut = Left "the checks did not finish in their time limit"

-- | Runs the checks whose name contains one of the patterns, or every check
-- where there is none; prints a line per check, and the reason under each
-- that failed. 'False' where a check failed or no check was selected.
runChecks :: [String] -> [Check] -> IO Bool
runChecks patterns cs = do
  let selected = filter (\(name, _) -> null patterns || any (`isInfixOf` name) patterns) cs
  oks <- mapM run selected
  if null selected
    then putStrLn "no check matches" >> pure False
    else pure (and oks)
  where
    run (name, Right ()) = putStrLn ("ok    " <> name) >> pure True
    run (name, Left why) = do
      putStrLn ("FAIL  " <> name)
      mapM_ (putStrLn . ("      " <>)) (lines why)
      pure False
