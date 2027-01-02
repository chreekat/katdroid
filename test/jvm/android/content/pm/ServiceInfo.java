package android.content.pm;

/** Any service. */
public class ServiceInfo {
    public CharSequence loadLabel(PackageManager packages) {
        return "service";
    }

    public int getIconResource() {
        return 1;
    }
}
