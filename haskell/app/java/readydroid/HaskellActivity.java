package readydroid;

import android.app.Activity;
import android.os.Bundle;

/** An activity that Haskell hears of. One that must extend another class can make the same calls. */
public abstract class HaskellActivity extends Activity {
    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        Haskell.created(this);
    }

    @Override
    protected void onStart() {
        super.onStart();
        Haskell.shown(this);
    }

    @Override
    protected void onResume() {
        super.onResume();
        Haskell.resumed(this);
    }

    @Override
    protected void onPause() {
        Haskell.paused(this);
        super.onPause();
    }

    @Override
    protected void onStop() {
        Haskell.hidden(this);
        super.onStop();
    }

    @Override
    protected void onDestroy() {
        Haskell.destroyed(this);
        super.onDestroy();
    }
}
