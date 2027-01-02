package readydroid.map;

import android.content.Context;
import org.maplibre.android.geometry.LatLng;
import org.maplibre.android.maps.MapLibreMap;
import org.maplibre.android.maps.MapView;
import org.maplibre.android.maps.OnMapReadyCallback;
import readydroid.HaskellListener;

/** Tells Haskell what MapLibre says: see App.hs. */
public final class MapEvents extends HaskellListener
        implements OnMapReadyCallback,
                MapView.OnDidFailLoadingMapListener,
                MapView.OnDidFinishRenderingMapListener,
                MapView.OnDidFinishRenderingFrameListener,
                MapLibreMap.OnCameraMoveListener,
                MapLibreMap.OnCameraIdleListener,
                MapLibreMap.OnMapClickListener {
    private static final int READY = 0;
    private static final int FAILED = 1;
    private static final int DRAWN = 2;
    private static final int MOVED = 3;
    private static final int RESTS = 4;
    private static final int FRAME = 5;
    /** Asked, not told. */
    private static final int TOUCHED = 0;

    public MapEvents(Context from) {
        super(from);
    }

    @Override
    public void onMapReady(MapLibreMap map) {
        tell(READY, map);
    }

    @Override
    public void onDidFailLoadingMap(String why) {
        tell(FAILED, why);
    }

    @Override
    public void onDidFinishRenderingMap(boolean fully) {
        if (fully) tell(DRAWN, null);
    }

    @Override
    public void onDidFinishRenderingFrame(boolean fully, double encoding, double rendering) {
        tell(FRAME, new double[] {encoding, rendering});
    }

    @Override
    public void onCameraMove() {
        tell(MOVED, null);
    }

    @Override
    public void onCameraIdle() {
        tell(RESTS, null);
    }

    @Override
    public boolean onMapClick(LatLng place) {
        return ask(TOUCHED, place);
    }
}
