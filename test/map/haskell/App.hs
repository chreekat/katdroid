{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}

-- | An app that has MapLibre draw a map from what is in the APK alone, of an
-- archive that it first puts in the app's storage. On the map are the symbols
-- of a route, as chartta has them, as views of Android's that Haskell moves
-- whenever the map moves, as layers that MapLibre draws, or both. A touch
-- goes from one to the next, and the log says how smoothly each went.
module App (handler) where

import Control.Monad (forM, unless, when, zipWithM_)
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
    , symbols :: [View]
    , places :: Object
    -- ^ Where the symbols are on Earth, as MapLibre takes it.
    , drawn :: IORef Bool
    , way :: IORef Way
    , moves :: IORef [(Word64, Word64)]
    -- ^ When the map moved, and until when Haskell was busy with it, the last
    -- first.
    , frames :: IORef [Double]
    -- ^ How long MapLibre took for each frame since, in seconds.
    }

-- | A symbol, and how far its place is from its upper left corner.
data View = View Object Float Float

-- | How the symbols are on the map.
data Way = Views | Layers | Both
    deriving (Bounded, Enum, Eq)

data Symbol = Symbol
    { label :: Text
    , latitude :: Double
    , longitude :: Double
    , turn :: Double
    -- ^ In degrees.
    , rightOf :: Bool
    -- ^ Whether the place is at its right edge and not in its middle.
    }

-- | The phone's own position, and a route of twenty waypoints: each has a
-- symbol and a label, and each leg a chevron.
route :: [Symbol]
route =
    Symbol "O" 58 20 0 False
        : [Symbol ">" (at (n + 0.5)) (from (n + 0.5)) (-45) False | n <- [1 .. 19]]
            <> concat
                [ [Symbol "+" (at n) (from n) 0 False, Symbol ("WPT " <> Text.pack (show number) <> " ") (at n) (from n) 0 True]
                | number <- [1 .. 20 :: Int]
                , let n = fromIntegral number
                ]
  where
    at n = 52 + 0.7 * n
    from n = 14 + 1.2 * n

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
    archive <- store env context "osm.pmtiles"
    source <- Text.readFile . Text.unpack =<< store env context "style.json"
    App (Text.replace "ARCHIVE" archive (Text.replace "\"SYMBOLS\"" features source)) <$> newIORef Nothing
  where
    features = Text.intercalate ", " (feature <$> route)
    feature symbol =
        "{ \"type\": \"Feature\", \"properties\": { \"text\": \"" <> label symbol
            <> "\", \"turn\": " <> Text.pack (show (turn symbol))
            <> ", \"anchor\": \"" <> (if rightOf symbol then "right" else "center")
            <> "\" }, \"geometry\": { \"type\": \"Point\", \"coordinates\": ["
            <> Text.pack (show (longitude symbol)) <> ", " <> Text.pack (show (latitude symbol))
            <> "] } }"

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
        -- Whose map it is must be seen on it.
        credit <- JNI.new env "android/widget/TextView" context [L activity]
        whose <- JNI.string env "\169 OpenStreetMap"
        JNI.run env credit "setText" "(Ljava/lang/CharSequence;)V" [L whose]
        JNI.run env credit "setTextColor" "(I)V" [I (-16777216)]
        JNI.run env credit "setBackgroundColor" "(I)V" [I (-1)]
        -- At the bottom right, above where Android may draw its bar.
        corner <- JNI.new env "android/widget/FrameLayout$LayoutParams" "(III)V" [I (-2), I (-2), I 85]
        JNI.run env corner "setMargins" "(IIII)V" [I 0, I 0, I 30, I 150]
        JNI.run env both "addView" "(Landroid/view/View;Landroid/view/ViewGroup$LayoutParams;)V" [L credit, L corner]
        JNI.run env activity "setContentView" "(Landroid/view/View;)V" [L both]
        events' <- JNI.new env "readydroid/map/MapEvents" context [L activity]
        screen <- Screen <$> JNI.keep env view' <*> JNI.keep env over' <*> JNI.keep env events' <*> newIORef Nothing
        writeIORef (shown app) (Just screen)
        listen view' events' "addOnDidFailLoadingMapListener" (mapView <> "$OnDidFailLoadingMapListener")
        listen view' events' "addOnDidFinishRenderingMapListener" (mapView <> "$OnDidFinishRenderingMapListener")
        listen view' events' "addOnDidFinishRenderingFrameListener" (mapView <> "$OnDidFinishRenderingFrameListener")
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
    Told _ 5 times -> onScreen $ \screen -> onMap screen $ \on -> do
        took <- sum <$> JNI.fromDoubles env times
        modifyIORef' (frames on) (took :)
    Told _ event _ -> unknown event
    Asked _ 0 place answer -> do
        note env . ("touched at " <>) =<< JNI.text env =<< JNI.call env place "toString" "()Ljava/lang/String;" []
        onScreen $ \screen -> onMap screen (next env screen)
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

begin :: Env -> Object -> App -> Screen -> Object -> IO ()
begin env activity app screen chart' = do
    -- MapLibre for Android takes no notice of where a style wants it.
    camera <- cameraAt env 60.17 27 3
    JNI.run env chart' "moveCamera" "(Lorg/maplibre/android/camera/CameraUpdate;)V" [L camera]
    symbols' <- forM route $ \symbol -> do
        shape <- JNI.new env "android/widget/TextView" "(Landroid/content/Context;)V" [L activity]
        content <- JNI.string env (label symbol)
        JNI.run env shape "setText" "(Ljava/lang/CharSequence;)V" [L content]
        JNI.run env shape "setTextColor" "(I)V" [I (-16777216)]
        JNI.run env shape "setRotation" "(F)V" [F (realToFrac (turn symbol))]
        JNI.run env (over screen) "addView" "(Landroid/view/View;II)V" [L shape, I (-2), I (-2)]
        JNI.run env shape "measure" "(II)V" [I 0, I 0]
        width <- JNI.call env shape "getMeasuredWidth" "()I" [] :: IO Int32
        height <- JNI.call env shape "getMeasuredHeight" "()I" [] :: IO Int32
        kept <- JNI.keep env shape
        pure (View kept (fromIntegral width / (if rightOf symbol then 1 else 2)) (fromIntegral height / 2))
    projection' <- JNI.call env chart' "getProjection" "()Lorg/maplibre/android/maps/Projection;" []
    places' <- JNI.doubles env (concat [[latitude symbol, longitude symbol] | symbol <- route])
    new <- Map
        <$> JNI.keep env chart'
        <*> JNI.keep env projection'
        <*> pure symbols'
        <*> JNI.keep env places'
        <*> newIORef False
        <*> newIORef Views
        <*> newIORef []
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

-- | The first time all of the map is drawn, sees what is there.
draw :: Env -> Screen -> Map -> IO ()
draw env screen on = do
    before <- readIORef (drawn on)
    unless before $ do
        writeIORef (drawn on) True
        -- There is land only from the right place and height.
        height <- JNI.call env (view screen) "getHeight" "()I" [] :: IO Int32
        edge <- JNI.new env "android/graphics/PointF" "(FF)V" [F 0, F (fromIntegral height / 2)]
        earth <- JNI.array env "java/lang/String" . pure =<< JNI.string env "earth"
        there <-
            JNI.call
                env
                (chart on)
                "queryRenderedFeatures"
                "(Landroid/graphics/PointF;[Ljava/lang/String;)Ljava/util/List;"
                [L edge, L earth] :: IO Object
        areas <- JNI.call env there "size" "()I" [] :: IO Int32
        note env ("map drawn, areas at its edge: " <> Text.pack (show areas))
        go env on

-- | Sends the camera on its way for five seconds, there or back.
go :: Env -> Map -> IO ()
go env on = do
    writeIORef (moves on) []
    writeIORef (frames on) []
    way' <- readIORef (way on)
    camera <- if way' == Layers then cameraAt env 60.17 27 3 else cameraAt env 57 22 3.7
    JNI.run env (chart on) "animateCamera" "(Lorg/maplibre/android/camera/CameraUpdate;I)V" [L camera, I 5000]

-- | Has the symbols on the map the next way, and moves it.
next :: Env -> Screen -> Map -> IO ()
next env screen on = do
    modifyIORef' (way on) (\way' -> if way' == maxBound then minBound else succ way')
    way' <- readIORef (way on)
    JNI.run env (over screen) "setVisibility" "(I)V" [I (if way' == Layers then 8 else 0)]
    style' <- JNI.call env (chart on) "getStyle" "()Lorg/maplibre/android/maps/Style;" [] :: IO Object
    name <- JNI.string env "symbols"
    layer <- JNI.call env style' "getLayer" "(Ljava/lang/String;)Lorg/maplibre/android/style/layers/Layer;" [L name] :: IO Object
    visible <- JNI.string env (if way' == Views then "none" else "visible")
    property <-
        JNI.callStatic
            env
            "org/maplibre/android/style/layers/PropertyFactory"
            "visibility"
            "(Ljava/lang/String;)Lorg/maplibre/android/style/layers/PropertyValue;"
            [L visible] :: IO Object
    properties <- JNI.array env "org/maplibre/android/style/layers/PropertyValue" [property]
    JNI.run env layer "setProperties" "([Lorg/maplibre/android/style/layers/PropertyValue;)V" [L properties]
    follow env on
    go env on

-- | Puts each symbol that is a view where its place now is on the screen.
follow :: Env -> Map -> IO ()
follow env on = do
    from <- getMonotonicTimeNSec
    way' <- readIORef (way on)
    unless (way' == Layers) $ do
        found <- JNI.doubles env (replicate (2 * length (symbols on)) 0)
        JNI.run env (projection on) "toScreenLocations" "([D[D)V" [L (places on), L found]
        zipWithM_ put (symbols on) . pairs =<< JNI.fromDoubles env found
    until' <- getMonotonicTimeNSec
    modifyIORef' (moves on) ((from, until') :)
  where
    put (View symbol left up) (x, y) = do
        JNI.run env symbol "setTranslationX" "(F)V" [F (realToFrac x - left)]
        JNI.run env symbol "setTranslationY" "(F)V" [F (realToFrac y - up)]
    pairs (x : y : others) = (x, y) : pairs others
    pairs _ = []

-- | Says how it went, once the camera rests.
rest :: Env -> Map -> IO ()
rest env on = do
    done <- readIORef (moves on)
    took <- readIORef (frames on)
    writeIORef (moves on) []
    writeIORef (frames on) []
    way' <- readIORef (way on)
    -- The camera also rests after shorter ways.
    when (length done >= 10) $ do
        let starts = fst <$> done
        note env $
            Text.pack (show (length route)) <> " symbols as "
                <> (case way' of Views -> "views"; Layers -> "layers"; Both -> "both")
                <> " moved " <> Text.pack (show (length done))
                <> " times, in us: Haskell " <> spread [fromIntegral (until' - from) / 1000 | (from, until') <- done]
                <> "; between moves " <> spread (zipWith (\late early -> fromIntegral (late - early) / 1000) starts (drop 1 starts))
                <> "; MapLibre's frames " <> spread ((* 1e6) <$> took)
  where
    spread :: [Double] -> Text
    spread [] = "none"
    spread times =
        Text.pack . unwords $
            [ name <> " " <> show (round (sort times !! ((length times - 1) * part `div` 100)) :: Int)
            | (name, part) <- [("half", 50), ("95%", 95), ("all", 100)]
            ]

-- | Also with the activity still there, when the code is about to go.
close :: Env -> App -> IO ()
close env app = readIORef (shown app) >>= traverse_ (\screen -> do
    writeIORef (shown app) Nothing
    for_ ["onPause", "onStop", "onDestroy"] $ \name -> JNI.run env (view screen) name "()V" []
    readIORef (ready screen) >>= traverse_ (\on ->
        traverse_ (JNI.release env) ([chart on, projection on, places on] <> [symbol | View symbol _ _ <- symbols on]))
    traverse_ (JNI.release env) [view screen, over screen, events screen])
