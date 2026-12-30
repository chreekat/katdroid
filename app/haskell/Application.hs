{-# LANGUAGE OverloadedStrings #-}

-- | What katdroid.HaskellActivity and an app's Haskell agree on. The app has
-- a module App with a value @handler@.
module Application (Handler, application, note) where

import Control.Exception (SomeException, displayException, handle)
import Control.Monad (when)
import Data.Int (Int32, Int64)
import Data.Text (Text)
import Data.Text qualified as Text
import Foreign (
    Ptr,
    StablePtr,
    castPtrToStablePtr,
    castStablePtrToPtr,
    deRefStablePtr,
    freeStablePtr,
    minusPtr,
    newStablePtr,
    nullPtr,
    plusPtr,
 )

import JNI (Env (..), Object (..), Value (..))
import JNI qualified

-- | Takes the JNI environment, the activity, the state it returned last, the
-- event's number and what comes with it, and returns the next state. It has
-- only types of base's: in a development build the caller is compiled and
-- the handler is not, and each has its own copy of every other package.
type Handler = Ptr () -> Ptr () -> Int64 -> Int32 -> Ptr () -> IO Int64

-- | A handler from what an app does when its activity is created, on each
-- event that its Java numbers from 2, and when the activity is destroyed.
-- The last two are not called if the first failed.
application ::
    (Env -> Object -> IO app) ->
    (Env -> Object -> app -> Int32 -> Object -> IO ()) ->
    (Env -> app -> IO ()) ->
    Handler
application created happened destroyed env' this' state event argument = case event of
    0 -> logging 0 (toState <$> (newStablePtr =<< created env this))
    1 -> 0 <$ withApp (\app -> destroyed env app >> freeStablePtr pointer)
    _ -> state <$ withApp (\app -> happened env this app event (Object argument))
  where
    env = Env env'
    this = Object this'
    pointer = castPtrToStablePtr (nullPtr `plusPtr` fromIntegral state)
    toState :: StablePtr app -> Int64
    toState app = fromIntegral (castStablePtrToPtr app `minusPtr` nullPtr)
    withApp act = when (state /= 0) (logging () (act =<< deRefStablePtr pointer))

    -- Java cannot catch what Haskell throws, so it goes to the log.
    logging :: a -> IO a -> IO a
    logging fallback = handle $ \e -> do
        note env ("failed: " <> Text.pack (displayException (e :: SomeException)))
        pure fallback

-- | Into Android's log, for reading over adb.
note :: Env -> Text -> IO ()
note env message = do
    tag <- JNI.string env "katdroid"
    content <- JNI.string env message
    JNI.runStatic env "android/util/Log" "i" "(Ljava/lang/String;Ljava/lang/String;)I" [L tag, L content]
