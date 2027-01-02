package android.app;

import android.content.Context;
import android.content.Intent;
import android.os.Bundle;

/** Shows nothing. */
public class Activity extends Context {
    public Intent getIntent() {
        return new Intent();
    }

    protected void onCreate(Bundle state) {}

    protected void onStart() {}

    protected void onResume() {}

    protected void onPause() {}

    protected void onStop() {}

    protected void onDestroy() {}
}
