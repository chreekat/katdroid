package android.content;

import android.app.NotificationManager;
import android.content.pm.PackageManager;

/** The app as a whole, or a part of it. */
public class Context {
    private static final Context APPLICATION = new Context();

    public Context getApplicationContext() {
        return APPLICATION;
    }

    public PackageManager getPackageManager() {
        return new PackageManager();
    }

    public <T> T getSystemService(Class<T> service) {
        return service.cast(new NotificationManager());
    }
}
