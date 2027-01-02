package readydroid;

/** The Haskell library's answers. */
public final class Answer {
    static {
        System.loadLibrary("answer-jni");
    }

    private Answer() {}

    public static native int answer(int question);
}
