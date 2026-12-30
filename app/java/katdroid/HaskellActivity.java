package katdroid;

import android.app.Activity;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;

/** An activity whose events go to the app's Haskell: see Application.hs. */
public abstract class HaskellActivity extends Activity {
    private static final int CREATED = 0;
    private static final int DESTROYED = 1;

    static {
        System.loadLibrary("app");
    }

    /** The one on the screen, for restart. */
    private static HaskellActivity shown;

    /** Haskell's own, from created to destroyed; 0 if there is none. */
    private long state;

    private native long event(long state, int number, Object argument);

    /** Tells Haskell of an event of the app's own, numbered from 2. */
    protected final void tell(int number, Object argument) {
        state = event(state, number, argument);
    }

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        shown = this;
        tell(CREATED, null);
    }

    @Override
    protected void onDestroy() {
        tell(DESTROYED, null);
        if (shown == this) shown = null;
        super.onDestroy();
    }

    /** Called by a development build, on any thread, when it has new code. */
    private static void restart() {
        new Handler(Looper.getMainLooper()).post(new Runnable() {
            @Override
            public void run() {
                if (shown == null) return;
                shown.tell(DESTROYED, null);
                shown.tell(CREATED, null);
            }
        });
    }
}
