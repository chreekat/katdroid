package katdroid.answer;

import android.app.Activity;
import android.os.Bundle;
import android.util.Log;
import android.view.Gravity;
import android.widget.TextView;

/** Shows what the Haskell library answers. */
public final class MainActivity extends Activity {
    static {
        System.loadLibrary("answer-jni");
    }

    private static native int answer(int question);

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        String text = "katdroid_answer(0) = " + answer(0);
        // For reading the answer over adb, without looking at the screen.
        Log.i("katdroid", text);
        TextView view = new TextView(this);
        view.setTextSize(32);
        // Clear of the action bar, which an app drawn edge to edge lies under.
        view.setGravity(Gravity.CENTER);
        view.setText(text);
        setContentView(view);
    }
}
