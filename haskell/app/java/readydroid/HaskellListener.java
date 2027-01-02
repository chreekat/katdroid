package readydroid;

import android.content.Context;

/**
 * What an app's Haskell hands to Android or a library to be called back
 * through. A development build may have other code by the time it is called;
 * then nothing is told, and what is asked is answered with no.
 */
public abstract class HaskellListener {
    private final Context from;
    private final int load = Haskell.load();

    /** The activity or service that the events are to come from. */
    protected HaskellListener(Context from) {
        this.from = from;
    }

    /** As in Haskell. */
    protected final void tell(int number, Object argument) {
        Haskell.tell(load, from, number, argument);
    }

    /** As in Haskell. */
    protected final boolean ask(int number, Object argument) {
        return load == Haskell.load() && Haskell.ask(from, number, argument);
    }
}
