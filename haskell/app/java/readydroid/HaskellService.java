package readydroid;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.Service;
import android.content.ComponentName;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.pm.ServiceInfo;
import android.os.IBinder;

/**
 * A foreground service that Haskell hears of: with it the app goes on while
 * the screen is off or another app is on it, for as long as a notification
 * shows. The manifest says what it is for (foregroundServiceType) and gives
 * it the label and icon that the notification has.
 */
public abstract class HaskellService extends Service {
    private static final int NOTIFICATION = 1;

    /** Before Haskell hears of it, as Android ends an app whose service is slow to show itself. */
    @Override
    public void onCreate() {
        super.onCreate();
        startForeground(NOTIFICATION, notification());
        Haskell.created(this);
    }

    /** What shows at first. */
    protected Notification notification() {
        PackageManager packages = getPackageManager();
        ServiceInfo service;
        try {
            service = packages.getServiceInfo(new ComponentName(this, getClass()), 0);
        } catch (PackageManager.NameNotFoundException e) {
            throw new IllegalStateException(e);
        }
        CharSequence label = service.loadLabel(packages);
        String channel = getClass().getName();
        getSystemService(NotificationManager.class).createNotificationChannel(
                new NotificationChannel(channel, label, NotificationManager.IMPORTANCE_LOW));
        return new Notification.Builder(this, channel)
                .setSmallIcon(service.getIconResource())
                .setContentTitle(label)
                .build();
    }

    /** Android does not start it again by itself. */
    @Override
    public int onStartCommand(Intent intent, int flags, int id) {
        return START_NOT_STICKY;
    }

    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }

    @Override
    public void onDestroy() {
        Haskell.destroyed(this);
        super.onDestroy();
    }
}
