package readydroid.jvm;

import android.content.Context;
import android.os.Looper;
import readydroid.Haskell;
import readydroid.HaskellActivity;
import readydroid.HaskellListener;
import readydroid.HaskellService;

/** Does to an app what Android does, and prints as it goes what the file `expected` has. */
public final class Main {
    /** Numbers of the app's own events: see App.hs. */
    private static final int CALL_JAVA = 0;
    private static final int TEXT = 1;
    private static final int THROW = 2;
    private static final int FROM_THREAD = 3;
    private static final int RESTART = 4;
    private static final int IS_YES = 5;

    /** Opens up what only Android calls. */
    private static final class Screen extends HaskellActivity {
        void create() {
            onCreate(null);
        }

        void show() {
            onStart();
            onResume();
        }

        void hide() {
            onPause();
            onStop();
        }

        void destroy() {
            onDestroy();
        }
    }

    private static final class Background extends HaskellService {}

    private static final class Listener extends HaskellListener {
        Listener(Context from) {
            super(from);
        }

        void hear(String text) {
            tell(TEXT, text);
        }

        boolean isYes(String text) {
            return ask(IS_YES, text);
        }
    }

    private static void step(String name) {
        if (!Looper.idle()) throw new AssertionError("something is still to run before: " + name);
        System.out.println("-- " + name);
    }

    public static void main(String[] arguments) throws InterruptedException {
        Looper.getMainLooper();

        step("a service starts the app, with no activity");
        Background service = new Background();
        service.onCreate();

        step("Haskell calls Java");
        Haskell.tell(service, CALL_JAVA, null);

        step("an activity comes and goes");
        Screen first = new Screen();
        first.create();
        first.show();
        first.hide();
        first.show();

        step("Haskell is told and asked");
        Haskell.tell(first, TEXT, "told");
        System.out.println(Haskell.ask(first, IS_YES, "yes"));
        System.out.println(Haskell.ask(first, IS_YES, "no"));

        step("what Haskell throws ends nothing");
        Haskell.tell(first, THROW, null);
        System.out.println(Haskell.ask(first, IS_YES, null));
        Haskell.tell(first, TEXT, "still there");

        step("another thread tells, and the main thread hears");
        Thread other = new Thread(() -> Haskell.tell(first, TEXT, "from another thread"));
        other.start();
        other.join();
        System.out.println("told");
        Looper.runNext();

        step("a thread of Haskell's hands work to the main thread");
        Haskell.tell(first, FROM_THREAD, null);
        Looper.runNext();
        Looper.runNext();

        step("new code takes over");
        Screen second = new Screen();
        second.create();
        Listener old = new Listener(first);
        old.hear("by a listener");
        System.out.println(old.isYes("yes"));
        Haskell.tell(first, RESTART, null);
        Looper.runNext();
        old.hear("for the old code");
        System.out.println(old.isYes("yes"));
        new Listener(first).hear("by a new listener");

        step("all is destroyed");
        second.destroy();
        first.hide();
        first.destroy();
        service.onDestroy();
        step("the end");
        // Haskell's threads would keep the process.
        System.exit(0);
    }
}
