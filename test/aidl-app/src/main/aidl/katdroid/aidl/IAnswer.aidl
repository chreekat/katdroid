package katdroid.aidl;

import android.net.Uri;
import katdroid.aidl.IListener;

/** What the service offers. */
interface IAnswer {
    /** Answers later, and from its own process. */
    oneway void ask(in Uri question, IListener listener);
}
