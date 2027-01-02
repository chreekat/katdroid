package readydroid.jvm;

/** What the Haskell under test calls: see App.hs. */
public class Calls {
    public static boolean not(boolean x) {
        return !x;
    }

    public static int addInts(int x, int y) {
        return x + y;
    }

    public static long addLongs(long x, long y) {
        return x + y;
    }

    public static float half(float x) {
        return x / 2;
    }

    /** One of each size, so that an argument out of its place shows. */
    public static double sum(boolean a, int b, long c, float d, double e, String f) {
        return (a ? 1 : 0) + b + c + d + e + f.length();
    }

    public static double[] doubled(double[] numbers) {
        double[] result = numbers.clone();
        for (int i = 0; i < result.length; i++) result[i] *= 2;
        return result;
    }

    public static String joined(String[] parts) {
        return String.join("+", parts);
    }

    public static void fails() {
        throw new IllegalStateException("as asked");
    }

    /** One whose text cannot be had. */
    public static void failsTwice() {
        throw new IllegalStateException() {
            @Override
            public String toString() {
                throw new UnsupportedOperationException();
            }
        };
    }

    private int count;

    public Calls(int count) {
        this.count = count;
    }

    public void increase() {
        count++;
    }

    public int count() {
        return count;
    }
}
