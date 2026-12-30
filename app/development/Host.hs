{-# LANGUAGE OverloadedStrings #-}

-- | The compiled half of a development build: it lets a GHCi on the
-- workstation run code in the app's process, and passes the app's events to
-- the handler that code last installed.
module Host () where

import Control.Concurrent (forkOS)
import Control.Exception (finally)
import Control.Monad (void, when)
import Data.Int (Int32, Int64)
import Data.Text qualified as Text
import Foreign (Ptr, StablePtr, castStablePtrToPtr, deRefStablePtr, nullPtr)
import Foreign.C (CString, CInt (..), peekCString, withCString)
import IServ.Remote.Interpreter (startInterpreter')
import System.Mem (performMajorGC)

import Application (Handler)
import JNI (Env (..), Object (..), Value (..))
import JNI qualified

-- | Sends what the process prints to whoever connects to the two ports that
-- follow the one given.
foreign import ccall "katdroid_print_to"
    printTo :: CInt -> IO ()

-- | Serves GHCi, keeping the packages that it sends in a directory. The
-- interpreter listens on the loopback address alone.
foreign export ccall "katdroid_serve"
    serve :: CInt -> CString -> IO ()

serve :: CInt -> CString -> IO ()
serve port directory = do
    path <- peekCString directory
    printTo port
    -- It ends with an exception when GHCi goes, and only the collector closes
    -- its port then. Left open, that would keep the next GHCi waiting.
    void (forkOS (startInterpreter' False False path (fromIntegral port) `finally` performMajorGC))

-- | Passes an event on to the handler, if there is one yet. The first time
-- that there is none, it starts to serve.
foreign export ccall "katdroid_dispatch"
    dispatch :: StablePtr Handler -> CInt -> Ptr () -> Ptr () -> Int64 -> Int32 -> Ptr () -> IO Int64

dispatch :: StablePtr Handler -> CInt -> Ptr () -> Ptr () -> Int64 -> Int32 -> Ptr () -> IO Int64
dispatch handler port env' this' state event argument
    | castStablePtrToPtr handler /= nullPtr = do
        handle <- deRefStablePtr handler
        handle env' this' state event argument
    | otherwise = do
        when (event == 0) $ do
            view <- JNI.new env "android/widget/TextView" "(Landroid/content/Context;)V" [L this]
            waiting <- JNI.string env "Waiting for GHCi"
            JNI.run env view "setText" "(Ljava/lang/CharSequence;)V" [L waiting]
            JNI.run env this "setContentView" "(Landroid/view/View;)V" [L view]
            when (port /= 0) $ do
                cache <- JNI.call env this "getCacheDir" "()Ljava/io/File;" []
                path <- JNI.text env =<< JNI.call env cache "getPath" "()Ljava/lang/String;" []
                withCString (Text.unpack path) (serve port)
        pure state
  where
    env = Env env'
    this = Object this'
