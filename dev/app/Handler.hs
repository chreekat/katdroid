-- | What Java and Haskell agree on, in the development and the release build.
module Handler (Handler) where

import Data.Int (Int32, Int64)
import Foreign (Ptr)

-- | Takes the JNI environment, the activity, the state it returned last, the
-- event's number and what comes with it, and returns the next state.
-- Only types of base's, which compiled and interpreted code see alike.
type Handler = Ptr () -> Ptr () -> Int64 -> Int32 -> Ptr () -> IO Int64
