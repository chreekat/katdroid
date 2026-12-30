{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE NamedFieldPuns #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RecordWildCards #-}

-- | An app that shows where the phone is and keeps each position in SQLite.
-- Java only passes on what Android tells it: see MainActivity.java.
module App (handler) where

import Control.Exception (SomeException, displayException, handle)
import Control.Monad (forM_, void, when)
import Data.Aeson (decodeStrictText)
import Data.Aeson.Text (encodeToLazyText)
import Data.Int (Int32)
import Data.Maybe (mapMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Lazy qualified as Lazy
import Database.SQLite3 (Database, SQLData (SQLText))
import Database.SQLite3 qualified as SQLite
import Foreign (StablePtr, castPtrToStablePtr, castStablePtrToPtr, deRefStablePtr, freeStablePtr, minusPtr, newStablePtr, nullPtr, plusPtr)

import Handler (Handler)
import JNI (Env (..), Object (..), Value (..))
import JNI qualified
import Position (Position (..))

data App = App
    { activity :: Object
    , view :: Object
    , database :: Database
    }

-- | The events, by the numbers that Java gives them.
handler :: Handler
handler env this state event argument = case event of
    0 -> number <$> created env' this'
    1 -> state <$ permitted env' this' state'
    2 -> state <$ located env' this' state' (Object argument)
    3 -> 0 <$ destroyed env' this' state'
    _ -> pure state
  where
    env' = Env env
    this' = Object this
    state' = castPtrToStablePtr (nullPtr `plusPtr` fromIntegral state)
    number app = fromIntegral (castStablePtrToPtr app `minusPtr` nullPtr)

-- | Also the size of the text, so that an edit of it is there to see.
version :: Int
version = 24

created :: Env -> Object -> IO (StablePtr App)
created env this = logging env (castPtrToStablePtr nullPtr) $ do
    activity <- JNI.keep env this
    view <- JNI.keep env =<< JNI.new env "android/widget/TextView" "(Landroid/content/Context;)V" [L this]
    JNI.run env view "setTextSize" "(F)V" [F (fromIntegral version)]
    -- Clear of the action bar, which an app drawn edge to edge lies under.
    JNI.run env view "setGravity" "(I)V" [I 17]
    -- A first position can take longer than the screen stays on.
    JNI.run env view "setKeepScreenOn" "(Z)V" [Z True]
    JNI.run env this "setContentView" "(Landroid/view/View;)V" [L view]

    name <- JNI.string env "positions.db"
    file <- JNI.call env this "getDatabasePath" "(Ljava/lang/String;)Ljava/io/File;" [L name]
    directory <- JNI.call env file "getParentFile" "()Ljava/io/File;" []
    JNI.run env directory "mkdirs" "()Z" []
    path <- JNI.text env =<< JNI.call env file "getPath" "()Ljava/lang/String;" []
    database <- SQLite.open path
    SQLite.exec database "CREATE TABLE IF NOT EXISTS positions (position TEXT NOT NULL)"

    let app = App{..}
    kept <- positions database
    display env app kept
    note env ("version " <> Text.pack (show version) <> " runs, kept from before: " <> count kept)

    permission <- JNI.string env fine
    granted <- JNI.call env this "checkSelfPermission" "(Ljava/lang/String;)I" [L permission]
    if granted == (0 :: Int32)
        then listen env app
        else do
            asked <- JNI.array env "java/lang/String" =<< mapM (JNI.string env) [fine, coarse]
            JNI.run env this "requestPermissions" "([Ljava/lang/String;I)V" [L asked, I 0]
    newStablePtr app
  where
    fine = "android.permission.ACCESS_FINE_LOCATION"
    -- Android grants the fine one only to an app that asks for both.
    coarse = "android.permission.ACCESS_COARSE_LOCATION"

-- | After the user has answered, whatever the answer.
permitted :: Env -> Object -> StablePtr App -> IO ()
permitted env _ state = withApp env state (listen env)

-- | Asks for positions from all that can tell them: indoors it may be long
-- until the satellites can.
listen :: Env -> App -> IO ()
listen env App{activity} = do
    manager <- locationManager env activity
    providers <- JNI.call env manager "getProviders" "(Z)Ljava/util/List;" [Z True]
    size <- JNI.call env providers "size" "()I" []
    forM_ [0 .. size - 1 :: Int32] $ \i -> do
        name <- JNI.call env providers "get" "(I)Ljava/lang/Object;" [I i]
        JNI.run
            env
            manager
            "requestLocationUpdates"
            "(Ljava/lang/String;JFLandroid/location/LocationListener;)V"
            [L name, J 1000, F 0, L activity]

located :: Env -> Object -> StablePtr App -> Object -> IO ()
located env _ state location = withApp env state $ \app@App{database} -> do
    provider <- JNI.text env =<< JNI.call env location "getProvider" "()Ljava/lang/String;" []
    latitude <- JNI.call env location "getLatitude" "()D" []
    longitude <- JNI.call env location "getLongitude" "()D" []
    time <- JNI.call env location "getTime" "()J" []
    SQLite.withStatement database "INSERT INTO positions VALUES (?)" $ \statement -> do
        SQLite.bind statement [SQLText (Lazy.toStrict (encodeToLazyText Position{..}))]
        void (SQLite.stepNoCB statement)
    kept <- positions database
    display env app kept
    -- Not where: a log is read by others than its phone's owner.
    note env ("position from " <> provider <> ", kept: " <> count kept)

destroyed :: Env -> Object -> StablePtr App -> IO ()
destroyed env _ state = withApp env state $ \App{..} -> do
    manager <- locationManager env activity
    JNI.run env manager "removeUpdates" "(Landroid/location/LocationListener;)V" [L activity]
    SQLite.close database
    mapM_ (JNI.release env) [view, activity]
    freeStablePtr state

-- | Does nothing if there is none, as when it could not be created.
withApp :: Env -> StablePtr App -> (App -> IO ()) -> IO ()
withApp env state act =
    when (castStablePtrToPtr state /= nullPtr) $ logging env () (act =<< deRefStablePtr state)

locationManager :: Env -> Object -> IO Object
locationManager env activity = do
    name <- JNI.string env "location"
    JNI.call env activity "getSystemService" "(Ljava/lang/String;)Ljava/lang/Object;" [L name]

-- | All that are kept, the newest first.
positions :: Database -> IO [Position]
positions database =
    SQLite.withStatement database "SELECT position FROM positions ORDER BY rowid DESC" rows
  where
    rows statement = SQLite.step statement >>= \case
        SQLite.Done -> pure []
        SQLite.Row -> do
            columns <- SQLite.columns statement
            (mapMaybe position columns <>) <$> rows statement
    position = \case
        SQLText json -> decodeStrictText json
        _ -> Nothing

display :: Env -> App -> [Position] -> IO ()
display env App{view} kept = do
    content <- JNI.string env (Text.unlines (["version " <> Text.pack (show version)] <> latest <> ["kept: " <> count kept]))
    JNI.run env view "setText" "(Ljava/lang/CharSequence;)V" [L content]
  where
    latest = case kept of
        [] -> ["no position yet"]
        Position{..} : _ -> [shown latitude, shown longitude, "from " <> provider]
    shown = Text.pack . show

count :: [a] -> Text
count = Text.pack . show . length

-- | Into Android's log, for reading over adb.
note :: Env -> Text -> IO ()
note env message = do
    tag <- JNI.string env "katdroid"
    content <- JNI.string env message
    JNI.runStatic env "android/util/Log" "i" "(Ljava/lang/String;Ljava/lang/String;)I" [L tag, L content]

-- | Java cannot catch what Haskell throws, so it goes to the log.
logging :: Env -> a -> IO a -> IO a
logging env fallback = handle $ \e -> do
    note env ("failed: " <> Text.pack (displayException (e :: SomeException)))
    pure fallback
