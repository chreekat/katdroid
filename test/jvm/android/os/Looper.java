package android.os;

import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;

/** Its main thread is the one that first uses it, and the test says when that runs what is posted. */
public final class Looper {
    private static final Looper MAIN = new Looper(Thread.currentThread());

    final LinkedBlockingQueue<Runnable> posted = new LinkedBlockingQueue<>();
    private final Thread thread;

    private Looper(Thread thread) {
        this.thread = thread;
    }

    public static Looper getMainLooper() {
        return MAIN;
    }

    public static Looper myLooper() {
        return Thread.currentThread() == MAIN.thread ? MAIN : null;
    }

    /** Not in Android: runs the next that is posted, which must come soon. */
    public static void runNext() throws InterruptedException {
        Runnable next = MAIN.posted.poll(10, TimeUnit.SECONDS);
        if (next == null) throw new AssertionError("nothing was posted to the main thread");
        next.run();
    }

    /** Not in Android. */
    public static boolean idle() {
        return MAIN.posted.isEmpty();
    }
}
