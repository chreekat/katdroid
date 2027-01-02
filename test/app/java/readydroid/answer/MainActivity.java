package readydroid.answer;

import android.app.Activity;
import android.os.Bundle;
import android.util.Log;
import android.view.Gravity;
import android.widget.TextView;
import readydroid.Answer;

/** Shows what the Haskell library answers. */
public final class MainActivity extends Activity {
    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        String text = "readydroid_answer(0) = " + Answer.answer(0);
        // For reading the answer over adb, without looking at the screen.
        Log.i("readydroid", text);
        TextView view = new TextView(this);
        view.setTextSize(32);
        // Clear of the action bar, which an app drawn edge to edge lies under.
        view.setGravity(Gravity.CENTER);
        view.setText(text);
        setContentView(view);
    }
}
