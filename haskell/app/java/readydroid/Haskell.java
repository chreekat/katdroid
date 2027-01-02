package readydroid;

import android.app.Activity;
import android.content.Context;
import android.os.Handler;
import android.os.Looper;
import java.util.ArrayList;
import java.util.List;

/**
 * The app's Haskell, which lives as long as the app's process: see
 * Application.hs. Activities and services come and go and tell it what
 * happens. It hears all of it on the main thread, one event within another
 * only where Android calls back in the middle of one.
 *
 * <p>A development build loads new code while the app runs. The old code is
 * told to end, and the new code to start; then the new code hears of each
 * activity and service there is, as if it had just come. Nothing is told to
 * the new code that the old code had asked for.
 */
public final class Haskell {
    private static final int STARTED = 0;
    private static final int ENDED = 1;
    private static final int CREATED = 2;
    private static final int SHOWN = 3;
    private static final int RESUMED = 4;
    private static final int PAUSED = 5;
    private static final int HIDDEN = 6;
    private static final int DESTROYED = 7;
    /** The app's own: from here every other number, from the next one the rest. */
    private static final int TOLD = 8;
    private static final int ASKED = 9;

    static {
        System.loadLibrary("app");
    }

    /** An activity or service, and the last of CREATED, SHOWN and RESUMED that holds for it. */
    private static final class Component {
        final Context context;
        int reached = CREATED;

        Component(Context context) {
            this.context = context;
        }
    }

    private static final Handler MAIN = new Handler(Looper.getMainLooper());

    /** The oldest first. */
    private static final List<Component> components = new ArrayList<Component>();

    /** What came while the app was starting. */
    private static final List<Runnable> waiting = new ArrayList<Runnable>();

    private static Context process;
    private static boolean starting;

    /** Haskell's own; 0 if it could not start. */
    private static long state;

    /** Counts how often code has been loaded. */
    private static volatile int load;

    private Haskell() {}

    /** Returns the state after STARTED and ENDED, and else the answer, if it is asked for one. */
    private static native long event(long state, int number, Object from, Object argument);

    /** Runs what Haskell handed to post. */
    private static native void run(long action);

    /** For an activity or a service to call once it is created. */
    public static void created(Context context) {
        components.add(new Component(context));
        if (process == null) {
            process = context.getApplicationContext();
            // How ghcid names a development build that it starts.
            start(context instanceof Activity ? ((Activity) context).getIntent().getStringExtra("readydroid") : null);
        } else {
            send(load, CREATED, context, null);
        }
    }

    /** For an activity to call as Android starts, resumes, pauses and stops it. */
    public static void shown(Activity activity) {
        reach(activity, SHOWN, SHOWN);
    }

    public static void resumed(Activity activity) {
        reach(activity, RESUMED, RESUMED);
    }

    public static void paused(Activity activity) {
        reach(activity, SHOWN, PAUSED);
    }

    public static void hidden(Activity activity) {
        reach(activity, CREATED, HIDDEN);
    }

    private static void reach(Context context, int reached, int number) {
        for (Component component : components) if (component.context == context) component.reached = reached;
        send(load, number, context, null);
    }

    /** For an activity or a service to call when it is destroyed. */
    public static void destroyed(Context context) {
        send(load, DESTROYED, context, null);
        for (int i = components.size() - 1; i >= 0; i--) if (components.get(i).context == context) components.remove(i);
    }

    /**
     * Tells of an event of the app's own, numbered from 0, that came to an
     * activity or service. Any thread may call it. What Haskell had asked for
     * comes through a HaskellListener instead.
     */
    public static void tell(Context from, int number, Object argument) {
        send(load, TOLD + 2 * number, from, argument);
    }

    /**
     * Asks Haskell to answer an event of the app's own, numbered from 0. The
     * answer is no if the event finds nobody. For the main thread alone. As
     * with tell, what Haskell had asked for goes through a HaskellListener.
     */
    public static boolean ask(Context from, int number, Object argument) {
        return !starting && event(state, ASKED + 2 * number, from, argument) != 0;
    }

    static int load() {
        return load;
    }

    static void tell(int load, Context from, int number, Object argument) {
        send(load, TOLD + 2 * number, from, argument);
    }

    private static void send(final int since, final int number, final Context from, final Object argument) {
        Runnable event = new Runnable() {
            @Override
            public void run() {
                if (since == load) event(state, number, from, argument);
            }
        };
        if (Looper.myLooper() != Looper.getMainLooper()) MAIN.post(event);
        else if (starting) waiting.add(event);
        else event.run();
    }

    private static void start(String name) {
        load++;
        starting = true;
        state = event(0, STARTED, process, name);
        starting = false;
        for (Component component : new ArrayList<Component>(components)) {
            for (int number = CREATED; number <= component.reached; number++) {
                send(load, number, component.context, null);
            }
        }
        List<Runnable> late = new ArrayList<Runnable>(waiting);
        waiting.clear();
        for (Runnable event : late) event.run();
    }

    /** Called by Haskell, on any thread, to have the main thread run something. */
    private static void post(final long action) {
        final int since = load;
        MAIN.post(new Runnable() {
            @Override
            public void run() {
                if (since == load) Haskell.run(action);
            }
        });
    }

    /** Called by a development build, on any thread, when it has new code. */
    private static void restart() {
        MAIN.post(new Runnable() {
            @Override
            public void run() {
                state = event(state, ENDED, process, null);
                start(null);
            }
        });
    }
}
