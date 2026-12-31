{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}

-- | An app that has MapLibre draw a map from what is in the APK alone, the
-- land from an archive that it first puts in the app's storage. Over the map
-- are symbols that are views of Android's, moved whenever the map moves.
module App (handler) where

import Control.Monad (forM, unless, zipWithM_)
import Data.Foldable (for_, traverse_)
import Data.IORef (IORef, modifyIORef', newIORef, readIORef, writeIORef)
import Data.Int (Int32)
import Data.List (sort)
import Data.Text (Text)
import Data.Text qualified as Text
import Data.Text.IO qualified as Text
import Data.Word (Word64)
import GHC.Clock (getMonotonicTimeNSec)

import Application (Event (..), Handler, application, note)
import JNI (Env, Object, Value (..))
import JNI qualified

data App = App
    { style :: Text
    , shown :: IORef (Maybe Screen)
    -- ^ While there is an activity.
    }

data Screen = Screen
    { view :: Object
    -- ^ The view with the map.
    , over :: Object
    -- ^ The view with the symbols.
    , events :: Object
    , ready :: IORef (Maybe Map)
    }

-- | Once MapLibre has it ready.
data Map = Map
    { chart :: Object
    , projection :: Object
    , symbols :: [Object]
    , places :: Object
    -- ^ Where the symbols are on Earth, as MapLibre takes it.
    , drawn :: IORef Bool
    , moves :: IORef [(Word64, Word64)]
    -- ^ When the symbols were moved, from when until when, the last first.
    }

handler :: Handler
handler = application started happened close

started :: Env -> Object -> IO App
started env context = do
    _ <- JNI.callStatic
        env
        "org/maplibre/android/MapLibre"
        "getInstance"
        "(Landroid/content/Context;)Lorg/maplibre/android/MapLibre;"
        [L context] :: IO Object
    archive <- store env context "land.pmtiles"
    source <- Text.readFile . Text.unpack =<< store env context "style.json"
    App (Text.replace "LAND" archive source) <$> newIORef Nothing

-- | Copies an asset into the app's storage, and says where it is.
store :: Env -> Object -> Text -> IO Text
store env context name = do
    directory <- JNI.call env context "getFilesDir" "()Ljava/io/File;" [] :: IO Object
    path <- (<> "/" <> name) <$> (JNI.text env =<< JNI.call env directory "getPath" "()Ljava/lang/String;" [])
    assets <- JNI.call env context "getAssets" "()Landroid/content/res/AssetManager;" [] :: IO Object
    asset <- JNI.string env name
    content <- JNI.call env assets "open" "(Ljava/lang/String;)Ljava/io/InputStream;" [L asset] :: IO Object
    file <- JNI.new env "java/io/File" "(Ljava/lang/String;)V" . pure . L =<< JNI.string env path
    to <- JNI.call env file "toPath" "()Ljava/nio/file/Path;" [] :: IO Object
    _ <- JNI.call env file "delete" "()Z" [] :: IO Bool
    options <- JNI.array env "java/nio/file/CopyOption" []
    JNI.runStatic
        env
        "java/nio/file/Files"
        "copy"
        "(Ljava/io/InputStream;Ljava/nio/file/Path;[Ljava/nio/file/CopyOption;)J"
        [L content, L to, L options]
    JNI.run env content "close" "()V" []
    pure path

-- | MapLibre's view wants to hear what becomes of the activity it is in.
happened :: Env -> App -> Event -> IO ()
happened env app = \case
    Created activity -> do
        view' <- JNI.new env mapView context [L activity]
        JNI.run env view' "onCreate" "(Landroid/os/Bundle;)V" [L JNI.none]
        over' <- JNI.new env "android/widget/FrameLayout" context [L activity]
        both <- JNI.new env "android/widget/FrameLayout" context [L activity]
        for_ [view', over'] $ \part -> JNI.run env both "addView" "(Landroid/view/View;)V" [L part]
        JNI.run env activity "setContentView" "(Landroid/view/View;)V" [L both]
        events' <- JNI.new env "katdroid/map/MapEvents" context [L activity]
        screen <- Screen <$> JNI.keep env view' <*> JNI.keep env over' <*> JNI.keep env events' <*> newIORef Nothing
        writeIORef (shown app) (Just screen)
        listen view' events' "addOnDidFailLoadingMapListener" (mapView <> "$OnDidFailLoadingMapListener")
        listen view' events' "addOnDidFinishRenderingMapListener" (mapView <> "$OnDidFinishRenderingMapListener")
        listen view' events' "getMapAsync" "org/maplibre/android/maps/OnMapReadyCallback"
    Shown _ -> tell "onStart"
    Resumed _ -> tell "onResume"
    Paused _ -> tell "onPause"
    Hidden _ -> tell "onStop"
    Destroyed _ -> close env app
    Told activity 0 chart' -> onScreen $ \screen -> do
        for_ ["Move", "Idle"] $ \what ->
            listen chart' (events screen) ("addOnCamera" <> what <> "Listener") (mapLibreMap <> "$OnCamera" <> what <> "Listener")
        listen chart' (events screen) "addOnMapClickListener" (mapLibreMap <> "$OnMapClickListener")
        begin env activity app screen chart'
    Told _ 1 why -> note env . ("failed: " <>) =<< JNI.text env why
    Told _ 2 _ -> onScreen $ \screen -> onMap screen (draw env screen)
    Told _ 3 _ -> onScreen $ \screen -> onMap screen (follow env)
    Told _ 4 _ -> onScreen $ \screen -> onMap screen (rest env)
    Told _ event _ -> unknown event
    Asked _ 0 place answer -> do
        note env . ("touched at " <>) =<< JNI.text env =<< JNI.call env place "toString" "()Ljava/lang/String;" []
        answer True
    Asked _ event _ _ -> unknown event
  where
    context = "(Landroid/content/Context;)V"
    mapView = "org/maplibre/android/maps/MapView"
    listen to with method interface = JNI.run env to method ("(L" <> interface <> ";)V") [L with]
    onScreen act = readIORef (shown app) >>= traverse_ act
    onMap screen act = readIORef (ready screen) >>= traverse_ act
    tell name = onScreen $ \screen -> JNI.run env (view screen) name "()V" []
    unknown event = fail ("an event that the app's Java does not have: " <> show event)

mapLibreMap :: String
mapLibreMap = "org/maplibre/android/maps/MapLibreMap"

-- | How many symbols, as many as a route of twenty waypoints has with their
-- labels.
count :: Int
count = 40

begin :: Env -> Object -> App -> Screen -> Object -> IO ()
begin env activity app screen chart' = do
    -- MapLibre for Android takes no notice of where a style wants it.
    camera <- cameraAt env 60.17 24.94 9
    JNI.run env chart' "moveCamera" "(Lorg/maplibre/android/camera/CameraUpdate;)V" [L camera]
    symbols' <- forM [1 .. count] $ \number -> do
        symbol <- JNI.new env "android/widget/TextView" "(Landroid/content/Context;)V" [L activity]
        label <- JNI.string env ("W" <> Text.pack (show number))
        JNI.run env symbol "setText" "(Ljava/lang/CharSequence;)V" [L label]
        JNI.run env (over screen) "addView" "(Landroid/view/View;II)V" [L symbol, I (-2), I (-2)]
        JNI.keep env symbol
    projection' <- JNI.call env chart' "getProjection" "()Lorg/maplibre/android/maps/Projection;" []
    places' <- JNI.doubles env (concat [[60.06 + 0.004 * n, 24.7 + 0.012 * n] | n <- fromIntegral <$> [1 .. count]])
    new <- Map
        <$> JNI.keep env chart'
        <*> JNI.keep env projection'
        <*> pure symbols'
        <*> JNI.keep env places'
        <*> newIORef False
        <*> newIORef []
    writeIORef (ready screen) (Just new)
    follow env new
    builder <- JNI.new env "org/maplibre/android/maps/Style$Builder" "()V" []
    json <- JNI.string env (style app)
    JNI.run
        env
        builder
        "fromJson"
        "(Ljava/lang/String;)Lorg/maplibre/android/maps/Style$Builder;"
        [L json]
    JNI.run env chart' "setStyle" "(Lorg/maplibre/android/maps/Style$Builder;)V" [L builder]

cameraAt :: Env -> Double -> Double -> Double -> IO Object
cameraAt env latitude longitude zoom = do
    place <- JNI.new env "org/maplibre/android/geometry/LatLng" "(DD)V" [D latitude, D longitude]
    JNI.callStatic
        env
        "org/maplibre/android/camera/CameraUpdateFactory"
        "newLatLngZoom"
        "(Lorg/maplibre/android/geometry/LatLng;D)Lorg/maplibre/android/camera/CameraUpdate;"
        [L place, D zoom]

-- | The first time all of the map is drawn, sends the camera on its way for
-- five seconds.
draw :: Env -> Screen -> Map -> IO ()
draw env screen on = do
    before <- readIORef (drawn on)
    unless before $ do
        writeIORef (drawn on) True
        -- The land is that wide only from the right place and height.
        height <- JNI.call env (view screen) "getHeight" "()I" [] :: IO Int32
        edge <- JNI.new env "android/graphics/PointF" "(FF)V" [F 0, F (fromIntegral height / 2)]
        there <-
            JNI.call
                env
                (chart on)
                "queryRenderedFeatures"
                "(Landroid/graphics/PointF;[Ljava/lang/String;)Ljava/util/List;"
                [L edge, L JNI.none] :: IO Object
        areas <- JNI.call env there "size" "()I" [] :: IO Int32
        note env ("map drawn, areas at its edge: " <> Text.pack (show areas))
        writeIORef (moves on) []
        camera <- cameraAt env 60.12 25.05 10.5
        JNI.run env (chart on) "animateCamera" "(Lorg/maplibre/android/camera/CameraUpdate;I)V" [L camera, I 5000]

-- | Puts each symbol where its place now is on the screen.
follow :: Env -> Map -> IO ()
follow env on = do
    from <- getMonotonicTimeNSec
    found <- JNI.doubles env (replicate (2 * count) 0)
    JNI.run env (projection on) "toScreenLocations" "([D[D)V" [L (places on), L found]
    zipWithM_ put (symbols on) . pairs =<< JNI.fromDoubles env found
    until' <- getMonotonicTimeNSec
    modifyIORef' (moves on) ((from, until') :)
  where
    put symbol (x, y) = do
        JNI.run env symbol "setTranslationX" "(F)V" [F (realToFrac x)]
        JNI.run env symbol "setTranslationY" "(F)V" [F (realToFrac y)]
    pairs (x : y : others) = (x, y) : pairs others
    pairs _ = []

-- | Says how it went, once the camera is where it was sent.
rest :: Env -> Map -> IO ()
rest env on = do
    done <- readIORef (moves on)
    writeIORef (moves on) []
    -- The camera also rests after shorter ways.
    unless (length done < 20) $ do
        let took = sort [until' - from | (from, until') <- done]
            starts = fst <$> done
            between = sort (zipWith (-) starts (drop 1 starts))
        note env $
            "symbols moved " <> Text.pack (show (length done))
                <> " times; each took, in us: " <> spread took
                <> "; from one to the next: " <> spread between
  where
    spread times =
        Text.pack . unwords $
            [ name <> " " <> show (times !! ((length times - 1) * part `div` 100) `div` 1000)
            | (name, part) <- [("half", 50), ("95%", 95), ("all", 100)]
            ]

-- | Also with the activity still there, when the code is about to go.
close :: Env -> App -> IO ()
close env app = readIORef (shown app) >>= traverse_ (\screen -> do
    writeIORef (shown app) Nothing
    for_ ["onPause", "onStop", "onDestroy"] $ \name -> JNI.run env (view screen) name "()V" []
    readIORef (ready screen) >>= traverse_ (\on ->
        traverse_ (JNI.release env) ([chart on, projection on, places on] <> symbols on))
    traverse_ (JNI.release env) [view screen, over screen, events screen])
