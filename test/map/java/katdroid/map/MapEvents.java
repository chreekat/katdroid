package katdroid.map;

import android.content.Context;
import katdroid.HaskellListener;
import org.maplibre.android.maps.MapLibreMap;
import org.maplibre.android.maps.MapView;
import org.maplibre.android.maps.OnMapReadyCallback;

/** Tells Haskell what MapLibre says: see App.hs. */
public final class MapEvents extends HaskellListener
        implements OnMapReadyCallback,
                MapView.OnDidFailLoadingMapListener,
                MapView.OnDidFinishRenderingMapListener {
    private static final int READY = 0;
    private static final int FAILED = 1;
    private static final int DRAWN = 2;

    private MapLibreMap map;

    public MapEvents(Context from) {
        super(from);
    }

    @Override
    public void onMapReady(MapLibreMap map) {
        this.map = map;
        tell(READY, map);
    }

    @Override
    public void onDidFailLoadingMap(String why) {
        tell(FAILED, why);
    }

    @Override
    public void onDidFinishRenderingMap(boolean fully) {
        if (fully) tell(DRAWN, map);
    }
}
