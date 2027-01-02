-- | Joins the app's Haskell to its Java, as development/Host.hs does in a
-- development build.
module Release () where

import Data.Int (Int32, Int64)
import Foreign (Ptr)

import App (handler)

foreign export ccall "Java_readydroid_Haskell_event"
    event :: Ptr () -> Ptr () -> Int64 -> Int32 -> Ptr () -> Ptr () -> IO Int64

event :: Ptr () -> Ptr () -> Int64 -> Int32 -> Ptr () -> Ptr () -> IO Int64
event env _ state number from = handler env from state number
