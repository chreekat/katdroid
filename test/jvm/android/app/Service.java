package android.app;

import android.content.Context;
import android.content.Intent;
import android.os.IBinder;
import android.util.Log;

/** Says when it goes to the foreground. */
public abstract class Service extends Context {
    public static final int START_NOT_STICKY = 2;

    public void onCreate() {}

    public int onStartCommand(Intent intent, int flags, int id) {
        return 0;
    }

    public abstract IBinder onBind(Intent intent);

    public void onDestroy() {}

    public final void startForeground(int id, Notification notification) {
        Log.i("android", "in the foreground");
    }
}
