package android.content.pm;

import android.content.ComponentName;

/** Knows every service. */
public class PackageManager {
    public static class NameNotFoundException extends Exception {}

    public ServiceInfo getServiceInfo(ComponentName component, int flags) throws NameNotFoundException {
        return new ServiceInfo();
    }
}
