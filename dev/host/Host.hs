-- | The half of a development build that is compiled: it lets a GHCi on the
-- workstation run code in the app's process, and passes the app's events to
-- the handler that code last installed.
module Host () where

import Control.Concurrent (forkOS)
import Control.Monad (void)
import Data.Int (Int32, Int64)
import Foreign (Ptr, StablePtr, castStablePtrToPtr, deRefStablePtr, nullPtr)
import Foreign.C (CString, peekCString)
import IServ.Remote.Interpreter (startInterpreter')

import Handler (Handler)

-- | Serves GHCi on a port of the phone's own, keeping the packages that GHCi
-- sends in a directory.
foreign export ccall "katdroid_serve"
    serve :: Int32 -> CString -> IO ()

serve :: Int32 -> CString -> IO ()
serve port directory = do
    path <- peekCString directory
    void (forkOS (startInterpreter' False False path (fromIntegral port)))

foreign export ccall "katdroid_dispatch"
    dispatch :: StablePtr Handler -> Ptr () -> Ptr () -> Int64 -> Int32 -> Ptr () -> IO Int64

dispatch :: StablePtr Handler -> Ptr () -> Ptr () -> Int64 -> Int32 -> Ptr () -> IO Int64
dispatch handler env this state event argument
    | castStablePtrToPtr handler == nullPtr = pure state
    | otherwise = do
        handle <- deRefStablePtr handler
        handle env this state event argument
