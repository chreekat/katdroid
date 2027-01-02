package readydroid.gps;

import android.view.MotionEvent;
import readydroid.Haskell;
import readydroid.HaskellActivity;

/** Passes on to Haskell what Android tells this app: see App.hs. */
public final class MainActivity extends HaskellActivity {
    private static final int PERMITTED = 0;
    private static final int TOUCHED = 2;

    /** After the user has answered, whatever the answer. */
    @Override
    public void onRequestPermissionsResult(int request, String[] permissions, int[] results) {
        Haskell.tell(this, PERMITTED, null);
    }

    @Override
    public boolean onTouchEvent(MotionEvent event) {
        return event.getAction() == MotionEvent.ACTION_DOWN && Haskell.ask(this, TOUCHED, event);
    }
}
