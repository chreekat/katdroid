{-# LANGUAGE TemplateHaskell #-}

-- | Apart from the code that changes often: compiling a splice for the phone
-- starts an emulator.
module Position (Position (..)) where

import Data.Aeson (defaultOptions)
import Data.Aeson.TH (deriveJSON)
import Data.Int (Int64)
import Data.Text (Text)

data Position = Position
    { provider :: Text
    , latitude :: Double
    , longitude :: Double
    , time :: Int64
    -- ^ in milliseconds since 1970
    }

deriveJSON defaultOptions ''Position
