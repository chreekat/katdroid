package android.os;

/** Posts to a looper. */
public class Handler {
    private final Looper looper;

    public Handler(Looper looper) {
        this.looper = looper;
    }

    public final boolean post(Runnable action) {
        return looper.posted.add(action);
    }
}
