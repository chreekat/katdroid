package readydroid.cpp;

import android.app.Activity;
import android.os.Bundle;
import android.widget.TextView;

/** Shows what C++ answers, which logs it too. */
public class MainActivity extends Activity {
    static {
        System.loadLibrary("answer");
    }

    private static native String answer(int question);

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        TextView view = new TextView(this);
        view.setText(answer(0));
        view.setFitsSystemWindows(true);
        setContentView(view);
    }
}
