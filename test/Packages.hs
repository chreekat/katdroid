{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TemplateHaskell #-}

-- | Uses packages from Hackage, and Template Haskell from one of them.
module Main (main) where

import Data.Aeson (decode, defaultOptions, encode)
import Data.Aeson.TH (deriveJSON)
import Data.Vector (Vector)
import Data.Vector qualified as Vector
import Database.SQLite3 (SQLData (SQLInteger))
import Database.SQLite3 qualified as SQLite
import Language.Haskell.TH (runIO, stringE)
import System.Exit (die)
import System.Info (arch)

newtype Numbers = Numbers {numbers :: Vector Int}
    deriving (Eq, Show)

deriveJSON defaultOptions ''Numbers

main :: IO ()
main = do
    let made = Numbers (Vector.enumFromTo 1 10)
    expect "aeson" (Just made) (decode (encode made))

    database <- SQLite.open ":memory:"
    total <- SQLite.withStatement database "SELECT sum(value) FROM json_each(?)" $ \statement -> do
        SQLite.bind statement [SQLite.SQLText "[20, 22]"]
        _ <- SQLite.step statement
        SQLite.columns statement
    expect "SQLite" [SQLInteger 42] total

    -- The compiler's machine is another.
    expect "splices run for" "aarch64" $(runIO (pure arch) >>= stringE)

expect :: (Eq a, Show a) => String -> a -> a -> IO ()
expect what wanted got
    | wanted == got = putStrLn (what <> ": " <> show got)
    | otherwise = die (what <> ": " <> show got <> " instead of " <> show wanted)
