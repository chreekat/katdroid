package katdroid.gps;

import android.app.Activity;
import android.location.Location;
import android.location.LocationListener;
import android.os.Bundle;

/** Passes on to Haskell what Android tells an app. */
public final class MainActivity extends Activity implements LocationListener {
    static {
        System.loadLibrary("gps");
    }

    /** Haskell's own, from created to destroyed; 0 if created failed. */
    private long state;

    private native long created();

    private native void permitted(long state);

    private native void located(long state, Location location);

    private native void destroyed(long state);

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        state = created();
    }

    @Override
    public void onRequestPermissionsResult(int request, String[] permissions, int[] results) {
        permitted(state);
    }

    @Override
    public void onLocationChanged(Location location) {
        located(state, location);
    }

    @Override
    protected void onDestroy() {
        destroyed(state);
        super.onDestroy();
    }
}
