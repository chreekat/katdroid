{-# LANGUAGE OverloadedStrings #-}

-- | Says what it hears of, and tries each way of calling Java.
module App (handler) where

import Control.Concurrent (forkIO, forkOS)
import Control.Exception (ErrorCall (..), throwIO, try)
import Control.Monad (forM, void)
import Data.Int (Int32, Int64)
import Data.Text (Text)
import Data.Text qualified as Text
import Foreign.C (CBool (..), CString, withCString)

import Application (Event (..), Handler, application, note, onMain)
import JNI (Env, JavaException (..), Object, Value (..))
import JNI qualified

foreign import ccall "readydroid_tell_java"
    tellJava :: CString -> CString -> Int64 -> IO CBool

handler :: Handler
handler = application started happened ended

started :: Env -> Object -> IO Object
started env process = do
    note env "started"
    JNI.keep env process

ended :: Env -> Object -> IO ()
ended env process = do
    JNI.release env process
    note env "ended"

happened :: Env -> Object -> Event -> IO ()
happened env process event = case event of
    Created from -> named from "created"
    Shown from -> named from "shown"
    Resumed from -> named from "resumed"
    Paused from -> named from "paused"
    Hidden from -> named from "hidden"
    Destroyed from -> named from "destroyed"
    Told _ 0 _ -> do
        results <- calls env process
        mapM_ (\(name, _) -> note env ("WRONG: " <> name)) (filter (not . snd) results)
        note env (Text.pack (show (length results)) <> " ways tried")
    Told _ 1 argument -> note env =<< JNI.text env argument
    Told _ 2 _ -> throwIO (ErrorCall "thrown by Haskell")
    Told _ 3 _ -> do
        -- On a thread of the runtime's own, and on one of the system's.
        void . forkIO $ do
            onMain (`note` "from a thread")
            void . forkOS $ onMain (`note` "from a bound thread")
    -- As a development build does when it has new code.
    Told _ 4 _ -> void . withCString "restart" $ \name -> withCString "()V" $ \signature -> tellJava name signature 0
    Told _ number _ -> note env ("unknown: " <> Text.pack (show number))
    Asked _ _ argument answer -> answer . (== "yes") =<< JNI.text env argument
  where
    named from what = do
        service <- JNI.instanceOf env from "android/app/Service"
        note env ((if service then "service " else "activity ") <> what)

-- | Each way of calling Java, and whether it gave what it should.
calls :: Env -> Object -> IO [(Text, Bool)]
calls env process = do
    object <- JNI.new env "readydroid/jvm/Calls" "(I)V" [I 41]
    JNI.run env object "increase" "()V" []
    hello <- JNI.string env "hello"
    again <- JNI.call env hello "toString" "()Ljava/lang/String;" []
    other <- JNI.string env "hello"
    sequence'
        [ ("boolean", static "not" "(Z)Z" [Z False] `is` True)
        , ("int", static "addInts" "(II)I" [I maxBound, I 1] `is` (minBound :: Int32))
        , ("long", static "addLongs" "(JJ)J" [J (2 ^ (40 :: Int)), J (-1)] `is` (2 ^ (40 :: Int) - 1 :: Int64))
        , ("float", static "half" "(F)F" [F 0.5] `is` (0.25 :: Float))
        , ("one of each", static "sum" "(ZIJFDLjava/lang/String;)D" [Z True, I 2, J 3, F 4.5, D 5.25, L hello] `is` (20.75 :: Double))
        , ("constructor and method", JNI.call env object "count" "()I" [] `is` (42 :: Int32))
        , ("text beyond ASCII", roundTrip "\0 \233 \955 \119070 \"" )
        , ("empty text", roundTrip "")
        , ("doubles", do
            numbers <- JNI.doubles env [1.5, -2]
            doubled <- static "doubled" "([D)[D" [L numbers]
            JNI.fromDoubles env doubled `is` [3, -4])
        , ("array", do
            parts <- JNI.array env "java/lang/String" [hello, other]
            joined <- static "joined" "([Ljava/lang/String;)Ljava/lang/String;" [L parts]
            JNI.text env joined `is` "hello+hello")
        , ("the same object", JNI.same env hello again `is` True)
        , ("not the same object", JNI.same env hello other `is` False)
        , ("instance of a parent", JNI.instanceOf env object "java/lang/Object" `is` True)
        , ("instance of another", JNI.instanceOf env object "java/lang/String" `is` False)
        , ("instance of no class", JNI.instanceOf env object "no/Class" `throws` "no class no/Class")
        , ("kept object", JNI.instanceOf env process "android/content/Context" `is` True)
        , ("exception", run "fails" "()V" `throws` "java.lang.IllegalStateException: as asked")
        , ("exception without text", run "failsTwice" "()V" `throws` "an exception that does not describe itself")
        , ("none pending after that", static "addInts" "(II)I" [I 1, I 1] `is` (2 :: Int32))
        , ("no such method", run "missing" "()V" `throws` "java.lang.NoSuchMethodError: missing")
        , ("no such class", JNI.runStatic env "no/Class" "x" "()V" [] `throws` "java.lang.NoClassDefFoundError: no/Class")
        , ("null", JNI.run env JNI.none "increase" "()V" [] `throws` "increase called on null")
        , ("null for text", JNI.text env JNI.none `throws` "null for a string")
        , ("another result", (static "addInts" "(II)I" [I 1, I 1] :: IO Int64) `throws` "another result than the caller expects: (II)I")
        ]
  where
    sequence' tried = forM tried (\(name, test) -> (,) name <$> test)
    static :: (JNI.Result a) => String -> String -> [Value] -> IO a
    static = JNI.callStatic env "readydroid/jvm/Calls"
    run name signature = JNI.runStatic env "readydroid/jvm/Calls" name signature []
    roundTrip content = (JNI.text env =<< JNI.string env content) `is` content

is :: (Eq a) => IO a -> a -> IO Bool
is act wanted = (== wanted) <$> act

throws :: IO a -> String -> IO Bool
throws act wanted = do
    outcome <- try act
    pure $ case outcome of
        Left (JavaException message) -> wanted == take (length wanted) message
        Right _ -> False
