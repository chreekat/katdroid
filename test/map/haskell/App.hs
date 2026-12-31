{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}

-- | An app that has MapLibre draw a map from what is in the APK alone.
module App (handler) where

import Data.Foldable (forM_)
import Data.IORef (IORef, newIORef, readIORef, writeIORef)
import Data.Int (Int32)
import Data.Text qualified as Text

import Application (Event (..), Handler, application, note)
import JNI (Env, Object, Value (..))
import JNI qualified

-- | The view with the map, while there is an activity.
newtype App = App (IORef (Maybe Object))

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
    App <$> newIORef Nothing

-- | MapLibre's view wants to hear what becomes of the activity it is in.
happened :: Env -> App -> Event -> IO ()
happened env app@(App shown) = \case
    Created activity -> do
        view <- JNI.keep env =<< JNI.new env mapView "(Landroid/content/Context;)V" [L activity]
        writeIORef shown (Just view)
        JNI.run env view "onCreate" "(Landroid/os/Bundle;)V" [L JNI.none]
        JNI.run env activity "setContentView" "(Landroid/view/View;)V" [L view]
        events <- JNI.new env "katdroid/map/MapEvents" "(Landroid/content/Context;)V" [L activity]
        let listen method interface = JNI.run env view method ("(L" <> interface <> ";)V") [L events]
        listen "addOnDidFailLoadingMapListener" (mapView <> "$OnDidFailLoadingMapListener")
        listen "addOnDidFinishRenderingMapListener" (mapView <> "$OnDidFinishRenderingMapListener")
        listen "getMapAsync" "org/maplibre/android/maps/OnMapReadyCallback"
    Shown _ -> tell "onStart"
    Resumed _ -> tell "onResume"
    Paused _ -> tell "onPause"
    Hidden _ -> tell "onStop"
    Destroyed _ -> close env app
    Told _ 0 ready -> do
        -- MapLibre for Android takes no notice of where a style wants it.
        place <- JNI.new env "org/maplibre/android/geometry/LatLng" "(DD)V" [D 60.17, D 24.94]
        camera <-
            JNI.callStatic
                env
                "org/maplibre/android/camera/CameraUpdateFactory"
                "newLatLngZoom"
                "(Lorg/maplibre/android/geometry/LatLng;D)Lorg/maplibre/android/camera/CameraUpdate;"
                [L place, D 9] :: IO Object
        JNI.run env ready "moveCamera" "(Lorg/maplibre/android/camera/CameraUpdate;)V" [L camera]
        builder <- JNI.new env "org/maplibre/android/maps/Style$Builder" "()V" []
        uri <- JNI.string env "asset://style.json"
        JNI.run
            env
            builder
            "fromUri"
            "(Ljava/lang/String;)Lorg/maplibre/android/maps/Style$Builder;"
            [L uri]
        JNI.run env ready "setStyle" "(Lorg/maplibre/android/maps/Style$Builder;)V" [L builder]
    Told _ 1 why -> note env . ("failed: " <>) =<< JNI.text env why
    Told _ 2 drawn -> readIORef shown >>= mapM_ (\view -> do
        -- The land is that wide only from the right place and height.
        height <- JNI.call env view "getHeight" "()I" [] :: IO Int32
        edge <- JNI.new env "android/graphics/PointF" "(FF)V" [F 0, F (fromIntegral height / 2)]
        there <-
            JNI.call
                env
                drawn
                "queryRenderedFeatures"
                "(Landroid/graphics/PointF;[Ljava/lang/String;)Ljava/util/List;"
                [L edge, L JNI.none] :: IO Object
        areas <- JNI.call env there "size" "()I" [] :: IO Int32
        note env ("map drawn, areas at its edge: " <> Text.pack (show areas)))
    Told _ event _ -> unknown event
    Asked _ event _ _ -> unknown event
  where
    mapView = "org/maplibre/android/maps/MapView"
    tell name = readIORef shown >>= mapM_ (\view -> JNI.run env view name "()V" [])
    unknown event = fail ("an event that the app's Java does not have: " <> show event)

-- | Also with the activity still there, when the code is about to go.
close :: Env -> App -> IO ()
close env (App shown) = readIORef shown >>= mapM_ (\view -> do
    writeIORef shown Nothing
    forM_ ["onPause", "onStop", "onDestroy"] $ \name -> JNI.run env view name "()V" []
    JNI.release env view)
