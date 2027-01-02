-- | Compiled in a development build too, where the app's Haskell is not.
module Run () where

import Control.Exception (finally)
import Foreign (Ptr, StablePtr, deRefStablePtr, freeStablePtr)

-- | What Application.onMain handed to Java.
foreign export ccall "Java_readydroid_Haskell_run"
    run :: Ptr () -> Ptr () -> StablePtr (Ptr () -> IO ()) -> IO ()

run :: Ptr () -> Ptr () -> StablePtr (Ptr () -> IO ()) -> IO ()
run env _ action = do
    act <- deRefStablePtr action
    act env `finally` freeStablePtr action
