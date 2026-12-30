package katdroid.gps;

import android.location.Location;
import android.location.LocationListener;
import katdroid.HaskellActivity;

/** Passes on to Haskell what Android tells this app: see App.hs. */
public final class MainActivity extends HaskellActivity implements LocationListener {
    private static final int PERMITTED = 2;
    private static final int LOCATED = 3;

    /** After the user has answered, whatever the answer. */
    @Override
    public void onRequestPermissionsResult(int request, String[] permissions, int[] results) {
        tell(PERMITTED, null);
    }

    @Override
    public void onLocationChanged(Location location) {
        tell(LOCATED, location);
    }
}
