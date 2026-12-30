{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TemplateHaskell #-}

-- | Adds two numbers up in SQLite, by way of a splice: what has once kept
-- GHC's loader from its work is C that calculates with long double.
module App (handler) where

import Control.Monad (when)
import Data.Aeson.TH (defaultOptions, deriveJSON)
import Data.Text.IO qualified as Text
import Database.SQLite3 (SQLData (SQLText))
import Database.SQLite3 qualified as SQLite

import Application (Handler)

newtype Unused = Unused Int

deriveJSON defaultOptions ''Unused

handler :: Handler
handler _ _ state _ _ = do
    -- Once is enough for each version, and the state outlives them all.
    when (state `mod` 20 == 0) $ do
        database <- SQLite.open ":memory:"
        columns <- SQLite.withStatement database "SELECT printf('%.2f', 1.5 + 2.25)" $ \statement ->
            SQLite.step statement *> SQLite.columns statement
        SQLite.close database
        mapM_ (Text.appendFile "answers") ["version 1: " <> answer <> "\n" | SQLText answer <- columns]
    pure (state + 1)
