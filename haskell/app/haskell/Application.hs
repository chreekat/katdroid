{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}

-- | What readydroid.Haskell in Java and an app's Haskell agree on. The app has
-- a module App with a value @handler@.
module Application (Handler, Event (..), application, onMain, note) where

import Control.Exception (SomeException, displayException, handle)
import Data.IORef (newIORef, readIORef, writeIORef)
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

-- | Takes the JNI environment, the activity or service that the event came
-- to, the state, the event's number and what comes with it, and returns what
-- Haskell.java says. It has only types of base's: in a development build the
-- caller is compiled and the handler is not, and each has its own copy of
-- every other package.
type Handler = Ptr () -> Ptr () -> Int64 -> Int32 -> Ptr () -> IO Int64

-- | Each comes with the activity or service that it came to. Which one that
-- is, 'JNI.instanceOf' and 'JNI.same' tell. Of those that are there when the
-- app's Haskell starts, it hears as if they had just come.
data Event
    = Created Object
    | -- | From here to 'Hidden' an activity can be seen.
      Shown Object
    | -- | From here to 'Paused' it has the user's attention.
      Resumed Object
    | Paused Object
    | Hidden Object
    | Destroyed Object
    | -- | What the app's Java told: the event's number and what came with it.
      Told Object Int32 Object
    | -- | What the app's Java asked, likewise, and what to give the answer to.
      -- It is no until given.
      Asked Object Int32 Object (Bool -> IO ())

-- | A handler from what an app does when its process starts, given Android's
-- context of the app as a whole, on each event, and before its code is
-- replaced.
--
-- If the first fails, no event is handled, and it must itself give back what
-- it had taken by then.
--
-- The last is for development: Android ends a process without a word. The
-- activities and services stay, but the code must let go of all else, end the
-- threads it started, and take back what it asked to be called for.
application ::
    (Env -> Object -> IO app) ->
    (Env -> app -> Event -> IO ()) ->
    (Env -> app -> IO ()) ->
    Handler
application started happened ended env' from' state number argument' = case number of
    0 -> logging env 0 (toState <$> (newStablePtr =<< started env from))
    1 -> 0 <$ withApp (\app -> ended env app >> freeStablePtr pointer)
    2 -> tell (Created from)
    3 -> tell (Shown from)
    4 -> tell (Resumed from)
    5 -> tell (Paused from)
    6 -> tell (Hidden from)
    7 -> tell (Destroyed from)
    _ -> case (number - 8) `divMod` 2 of
        (own, 0) -> tell (Told from own argument)
        (own, _) -> do
            answer <- newIORef False
            _ <- tell (Asked from own argument (writeIORef answer))
            readIORef answer >>= \case
                True -> pure 1
                False -> pure 0
  where
    env = Env env'
    from = Object from'
    argument = Object argument'
    pointer = castPtrToStablePtr (nullPtr `plusPtr` fromIntegral state)
    toState :: StablePtr app -> Int64
    toState app = fromIntegral (castStablePtrToPtr app `minusPtr` nullPtr)
    tell event = 0 <$ withApp (\app -> happened env app event)
    withApp act
        | state /= 0 = logging env () (act =<< deRefStablePtr pointer)
        | otherwise = note env ("not started, so nothing hears of event " <> Text.pack (show number))

-- | Java cannot catch what Haskell throws, so it goes to the log.
logging :: Env -> a -> IO a -> IO a
logging env fallback = handle $ \e -> do
    note env ("failed: " <> Text.pack (displayException (e :: SomeException)))
    pure fallback

foreign import ccall "readydroid_post"
    post :: StablePtr (Ptr () -> IO ()) -> IO ()

-- | Has the main thread run something soon, as Android's views want. For
-- threads that Haskell started; they have no 'Env' of their own. A thread
-- must have ended when the app's last function has: what one that lives on
-- hands over would run beside the new code.
onMain :: (Env -> IO ()) -> IO ()
onMain act = post =<< newStablePtr (\env -> logging (Env env) () (act (Env env)))

-- | Into Android's log, for reading over adb.
note :: Env -> Text -> IO ()
note env message = do
    tag <- JNI.string env "readydroid"
    content <- JNI.string env message
    JNI.runStatic env "android/util/Log" "i" "(Ljava/lang/String;Ljava/lang/String;)I" [L tag, L content]
