{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE NamedFieldPuns #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE RecordWildCards #-}

-- | An app that shows where the phone is and keeps each position in SQLite,
-- also while its screen is off or another app's is on. Java only passes on
-- what Android tells it: see MainActivity.java and Tracking.java.
module App (handler) where

import Control.Concurrent (ThreadId, forkIO, killThread, threadDelay)
import Control.Monad (forM_, forever, void, when)
import Data.Aeson (decodeStrictText)
import Data.Aeson.Text (encodeToLazyText)
import Data.IORef (IORef, modifyIORef', newIORef, readIORef, writeIORef)
import Data.Int (Int32)
import Data.Maybe (mapMaybe)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.Lazy qualified as Lazy
import Database.SQLite3 (Database, SQLData (SQLText))
import Database.SQLite3 qualified as SQLite

import Application (Event (..), Handler, application, note, onMain)
import JNI (Env, Object, Value (..))
import JNI qualified
import Position (Position (..))

data App = App
    { database :: Database
    , screen :: IORef (Maybe Screen)
    , tracker :: IORef (Maybe Tracker)
    }

-- | What the newest activity shows.
data Screen = Screen
    { activity :: Object
    , view :: Object
    }

-- | The service that tracks, and what Android tells positions to.
data Tracker = Tracker
    { service :: Object
    , listener :: Object
    , watch :: ThreadId
    -- ^ Tells how many positions came of late.
    , came :: IORef Int
    }

handler :: Handler
handler = application started happened ended

started :: Env -> Object -> IO App
started env context = do
    name <- JNI.string env "positions.db"
    file <- JNI.call env context "getDatabasePath" "(Ljava/lang/String;)Ljava/io/File;" [L name]
    directory <- JNI.call env file "getParentFile" "()Ljava/io/File;" []
    JNI.run env directory "mkdirs" "()Z" []
    path <- JNI.text env =<< JNI.call env file "getPath" "()Ljava/lang/String;" []
    database <- SQLite.open path
    SQLite.exec database "CREATE TABLE IF NOT EXISTS positions (position TEXT NOT NULL)"
    screen <- newIORef Nothing
    tracker <- newIORef Nothing
    kept <- positions database
    note env ("kept from before: " <> count kept)
    pure App{..}

ended :: Env -> App -> IO ()
ended env app@App{database} = do
    untrack env app
    close env app
    SQLite.close database

happened :: Env -> App -> Event -> IO ()
happened env app@App{screen} = \case
    Created component -> do
        service <- isTracking component
        if service then track env app component else open env app component
    Destroyed component -> do
        service <- isTracking component
        newest <- readIORef screen >>= maybe (pure False) (JNI.same env component . activity)
        if service then untrack env app else when newest (close env app)
    Told activity 0 _ -> permitted env app activity
    Told _ 1 location -> located env app location
    Asked activity 2 _ answer -> answer True *> touched env app activity
    Shown _ -> pure ()
    Resumed _ -> pure ()
    Paused _ -> pure ()
    Hidden _ -> note env "not in sight"
    Told _ event _ -> unknown event
    Asked _ event _ _ -> unknown event
  where
    isTracking component = JNI.instanceOf env component "readydroid/gps/Tracking"
    unknown event = fail ("an event that the app's Java does not have: " <> show event)

open :: Env -> App -> Object -> IO ()
open env app@App{database, screen} this = do
    activity <- JNI.keep env this
    view <- JNI.keep env =<< JNI.new env "android/widget/TextView" "(Landroid/content/Context;)V" [L this]
    JNI.run env view "setTextSize" "(F)V" [F 24]
    -- Clear of the action bar, which an app drawn edge to edge lies under.
    JNI.run env view "setGravity" "(I)V" [I 17]
    -- A first position can take longer than the screen stays on.
    JNI.run env view "setKeepScreenOn" "(Z)V" [Z True]
    JNI.run env this "setContentView" "(Landroid/view/View;)V" [L view]
    close env app
    writeIORef screen (Just Screen{..})
    display env app =<< positions database

    allowed <- mayLocate env this
    if allowed
        then startTracking env this
        else do
            -- Android grants the fine one only to an app that asks for the
            -- coarse one too. Without the last, tracking has no notification.
            asked <- JNI.array env "java/lang/String" =<< mapM (JNI.string env)
                [ fineLocation
                , "android.permission.ACCESS_COARSE_LOCATION"
                , "android.permission.POST_NOTIFICATIONS"
                ]
            JNI.run env this "requestPermissions" "([Ljava/lang/String;I)V" [L asked, I 0]

-- | Lets go of the activity on the screen, if there is one.
close :: Env -> App -> IO ()
close env App{screen} = readIORef screen >>= mapM_ (\Screen{..} -> do
    writeIORef screen Nothing
    mapM_ (JNI.release env) [view, activity])

-- | A touch ends the tracking, or has it begin again.
touched :: Env -> App -> Object -> IO ()
touched env App{tracker} activity = readIORef tracker >>= \case
    Nothing -> startTracking env activity
    Just Tracker{service} -> JNI.run env service "stopSelf" "()V" []

-- | The user has answered, whatever the answer.
permitted :: Env -> App -> Object -> IO ()
permitted env App{screen} activity = do
    allowed <- mayLocate env activity
    if allowed
        then startTracking env activity
        else readIORef screen >>= mapM_ (\shown -> say env shown "may not know where the phone is")

mayLocate :: Env -> Object -> IO Bool
mayLocate env context = do
    permission <- JNI.string env fineLocation
    granted <- JNI.call env context "checkSelfPermission" "(Ljava/lang/String;)I" [L permission]
    pure (granted == (0 :: Int32))

fineLocation :: Text
fineLocation = "android.permission.ACCESS_FINE_LOCATION"

startTracking :: Env -> Object -> IO ()
startTracking env context = do
    intent <- JNI.new env "android/content/Intent" "()V" []
    service <- JNI.string env "readydroid.gps.Tracking"
    JNI.run
        env
        intent
        "setClassName"
        "(Landroid/content/Context;Ljava/lang/String;)Landroid/content/Intent;"
        [L context, L service]
    JNI.run
        env
        context
        "startForegroundService"
        "(Landroid/content/Intent;)Landroid/content/ComponentName;"
        [L intent]

-- | Asks for positions from all that can tell them: indoors it may be long
-- until the satellites can.
track :: Env -> App -> Object -> IO ()
track env App{tracker} this = do
    service <- JNI.keep env this
    listener <- JNI.keep env =<< JNI.new env "readydroid/gps/Locations" "(Landroid/content/Context;)V" [L this]
    came <- newIORef 0
    watch <- forkIO . forever $ do
        threadDelay 10_000_000
        onMain $ \main -> do
            n <- readIORef came
            writeIORef came 0
            note main ("positions in 10 s: " <> Text.pack (show n))
    writeIORef tracker (Just Tracker{..})
    manager <- system env this "location"
    providers <- JNI.call env manager "getProviders" "(Z)Ljava/util/List;" [Z True]
    size <- JNI.call env providers "size" "()I" []
    forM_ [0 .. size - 1 :: Int32] $ \i -> do
        provider <- JNI.call env providers "get" "(I)Ljava/lang/Object;" [I i]
        JNI.run
            env
            manager
            "requestLocationUpdates"
            "(Ljava/lang/String;JFLandroid/location/LocationListener;)V"
            [L provider, J 1000, F 0, L listener]
    note env "tracking"

untrack :: Env -> App -> IO ()
untrack env App{tracker} = readIORef tracker >>= mapM_ (\Tracker{..} -> do
    writeIORef tracker Nothing
    killThread watch
    manager <- system env service "location"
    JNI.run env manager "removeUpdates" "(Landroid/location/LocationListener;)V" [L listener]
    mapM_ (JNI.release env) [listener, service]
    note env "no longer tracking")

system :: Env -> Object -> Text -> IO Object
system env context service = do
    name <- JNI.string env service
    JNI.call env context "getSystemService" "(Ljava/lang/String;)Ljava/lang/Object;" [L name]

located :: Env -> App -> Object -> IO ()
located env app@App{database, tracker} location = do
    readIORef tracker >>= mapM_ (\Tracker{came} -> modifyIORef' came (+ 1))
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
display env App{screen} kept =
    readIORef screen >>= mapM_ (\shown -> say env shown (Text.unlines (latest <> ["kept: " <> count kept])))
  where
    latest = case kept of
        [] -> ["no position yet"]
        Position{..} : _ -> [number latitude, number longitude, "from " <> provider]
    number = Text.pack . show

say :: Env -> Screen -> Text -> IO ()
say env Screen{view} words' = do
    content <- JNI.string env words'
    JNI.run env view "setText" "(Ljava/lang/CharSequence;)V" [L content]

count :: [a] -> Text
count = Text.pack . show . length
