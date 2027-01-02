package readydroid.gps;

import android.content.Context;
import android.location.Location;
import android.location.LocationListener;
import readydroid.HaskellListener;

/** Tells Haskell where the phone is: see App.hs. */
public final class Locations extends HaskellListener implements LocationListener {
    private static final int LOCATED = 1;

    public Locations(Context from) {
        super(from);
    }

    @Override
    public void onLocationChanged(Location location) {
        tell(LOCATED, location);
    }
}
