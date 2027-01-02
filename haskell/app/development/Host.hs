{-# LANGUAGE OverloadedStrings #-}

-- | The compiled half of a development build: it lets a GHCi on the
-- workstation run code in the app's process, and passes the app's events to
-- the handler that code last installed.
module Host () where

import Control.Concurrent (forkOS)
import Control.Exception (uninterruptibleMask)
import Control.Monad (void, when)
import Data.IORef (newIORef)
import Data.Int (Int32, Int64)
import Data.Text qualified as Text
import Foreign (Ptr, StablePtr, castStablePtrToPtr, deRefStablePtr, nullPtr)
import Foreign.C (CInt (..), CString, peekCString, withCString)
import GHC.IO.Device (IODeviceType (Stream))
import GHC.IO.Handle.FD (fdToHandle')
import GHCi.Message (Pipe (..))
import GHCi.Server (serv)
import IServ.Remote.Interpreter (hook)
import System.IO (BufferMode (NoBuffering), IOMode (ReadWriteMode), hSetBuffering)

import Application (Handler)
import JNI (Env (..), Object (..), Value (..))
import JNI qualified

foreign import ccall "readydroid_listen"
    listen :: CString -> IO CInt

foreign import ccall "readydroid_accept"
    accept :: CInt -> IO CInt

-- | Lets one GHCi in over adb, by the name given first, keeping the packages
-- that it sends in the directory. Returns once adb can connect.
foreign export ccall "readydroid_serve"
    serve :: CString -> CString -> IO ()

serve :: CString -> CString -> IO ()
serve name directory = do
    path <- peekCString directory
    listening <- listen name
    void . forkOS $ do
        connected <- fromIntegral <$> accept listening
        handle <- fdToHandle' connected (Just Stream) True "GHCi" ReadWriteMode True
        hSetBuffering handle NoBuffering
        leftovers <- newIORef Nothing
        let pipe = Pipe{pipeRead = handle, pipeWrite = handle, pipeLeftovers = leftovers}
        uninterruptibleMask $ serv False (hook False False path pipe) pipe

-- | Passes an event on to the handler, if there is one yet. Without one, the
-- process has just started. It serves if ghcid started it, which gives a name.
foreign export ccall "readydroid_dispatch"
    dispatch :: StablePtr Handler -> Ptr () -> Ptr () -> Int64 -> Int32 -> Ptr () -> IO Int64

dispatch :: StablePtr Handler -> Ptr () -> Ptr () -> Int64 -> Int32 -> Ptr () -> IO Int64
dispatch handler env' from' state number argument
    | castStablePtrToPtr handler /= nullPtr = do
        handle <- deRefStablePtr handler
        handle env' from' state number argument
    | number == 0 && argument /= nullPtr = do
        cache <- JNI.call env from "getCacheDir" "()Ljava/io/File;" []
        path <- JNI.text env =<< JNI.call env cache "getPath" "()Ljava/lang/String;" []
        name <- JNI.text env (Object argument)
        0 <$ withCString (Text.unpack name) (withCString (Text.unpack path) . serve)
    | otherwise = do
        -- In each activity as it is created.
        activity <- if number == 2 then JNI.instanceOf env from "android/app/Activity" else pure False
        when activity $ do
            view <- JNI.new env "android/widget/TextView" "(Landroid/content/Context;)V" [L from]
            waiting <- JNI.string env "Waiting for ghcid, which must have started this app"
            JNI.run env view "setText" "(Ljava/lang/CharSequence;)V" [L waiting]
            JNI.run env from "setContentView" "(Landroid/view/View;)V" [L view]
        pure 0
  where
    env = Env env'
    from = Object from'
