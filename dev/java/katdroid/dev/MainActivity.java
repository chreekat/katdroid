package katdroid.dev;

import android.app.Activity;
import android.location.Location;
import android.location.LocationListener;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.widget.TextView;

/** Passes on to Haskell what Android tells an app, one method for all of it. */
public final class MainActivity extends Activity implements LocationListener {
    static final int CREATED = 0;
    static final int PERMITTED = 1;
    static final int LOCATED = 2;
    static final int DESTROYED = 3;

    static {
        System.loadLibrary("dev");
    }

    /** The one on the screen, for reload. */
    private static MainActivity shown;

    /** Haskell's own. */
    private long state;

    private native long event(long state, int number, Object argument);

    /** Puts the code last loaded in the place of what ran before. */
    private static native void swap();

    private static native void serve(int port, String directory);

    /** Called from GHCi's thread. */
    static void reload() {
        new Handler(Looper.getMainLooper()).post(new Runnable() {
            @Override
            public void run() {
                MainActivity activity = shown;
                if (activity != null) activity.tell(DESTROYED, null);
                swap();
                if (activity != null) activity.tell(CREATED, null);
            }
        });
    }

    private void tell(int number, Object argument) {
        state = event(state, number, argument);
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        if (shown == null) serve(7010, getCacheDir().getPath());
        shown = this;
        TextView waiting = new TextView(this);
        waiting.setText("Waiting for GHCi");
        setContentView(waiting);
        tell(CREATED, null);
    }

    @Override
    public void onRequestPermissionsResult(int request, String[] permissions, int[] results) {
        tell(PERMITTED, null);
    }

    @Override
    public void onLocationChanged(Location location) {
        tell(LOCATED, location);
    }

    @Override
    protected void onDestroy() {
        tell(DESTROYED, null);
        shown = null;
        super.onDestroy();
    }
}
