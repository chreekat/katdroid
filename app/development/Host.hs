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
import Foreign.C (CBool (..), CInt (..), CString, peekCString, withCString)
import GHC.IO.Device (IODeviceType (Stream))
import GHC.IO.Handle.FD (fdToHandle')
import GHCi.Message (Pipe (..))
import GHCi.Server (serv)
import IServ.Remote.Interpreter (hook)
import System.IO (BufferMode (NoBuffering), IOMode (ReadWriteMode), hSetBuffering)

import Application (Handler)
import JNI (Env (..), Object (..), Value (..))
import JNI qualified

foreign import ccall "katdroid_listen"
    listen :: IO CInt

foreign import ccall "katdroid_accept"
    accept :: CInt -> IO CInt

-- | Lets one GHCi in over adb, keeping the packages that it sends in a
-- directory. Returns once adb can connect.
foreign export ccall "katdroid_serve"
    serve :: CString -> IO ()

serve :: CString -> IO ()
serve directory = do
    path <- peekCString directory
    listening <- listen
    void . forkOS $ do
        connected <- fromIntegral <$> accept listening
        handle <- fdToHandle' connected (Just Stream) True "GHCi" ReadWriteMode True
        hSetBuffering handle NoBuffering
        leftovers <- newIORef Nothing
        let pipe = Pipe{pipeRead = handle, pipeWrite = handle, pipeLeftovers = leftovers}
        uninterruptibleMask $ serv False (hook False False path pipe) pipe

-- | Passes an event on to the handler, if there is one yet. The first time
-- that there is none, it starts to serve.
foreign export ccall "katdroid_dispatch"
    dispatch :: StablePtr Handler -> CBool -> Ptr () -> Ptr () -> Int64 -> Int32 -> Ptr () -> IO Int64

dispatch :: StablePtr Handler -> CBool -> Ptr () -> Ptr () -> Int64 -> Int32 -> Ptr () -> IO Int64
dispatch handler serves env' this' state event argument
    | castStablePtrToPtr handler /= nullPtr = do
        handle <- deRefStablePtr handler
        handle env' this' state event argument
    | otherwise = do
        when (event == 0) $ do
            view <- JNI.new env "android/widget/TextView" "(Landroid/content/Context;)V" [L this]
            waiting <- JNI.string env "Waiting for GHCi"
            JNI.run env view "setText" "(Ljava/lang/CharSequence;)V" [L waiting]
            JNI.run env this "setContentView" "(Landroid/view/View;)V" [L view]
            when (serves /= 0) $ do
                cache <- JNI.call env this "getCacheDir" "()Ljava/io/File;" []
                path <- JNI.text env =<< JNI.call env cache "getPath" "()Ljava/lang/String;" []
                withCString (Text.unpack path) serve
        pure state
  where
    env = Env env'
    this = Object this'
