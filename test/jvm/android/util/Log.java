package android.util;

/** Prints to where the test looks. */
public final class Log {
    private Log() {}

    /** The first line alone: what Haskell throws goes on to say where in GHC. */
    public static int i(String tag, String message) {
        System.out.println(message.lines().findFirst().orElse(""));
        return 0;
    }
}
