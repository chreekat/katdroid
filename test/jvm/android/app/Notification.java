package android.app;

import android.content.Context;

/** Shows nowhere. */
public class Notification {
    public static class Builder {
        public Builder(Context context, String channel) {}

        public Builder setSmallIcon(int icon) {
            return this;
        }

        public Builder setContentTitle(CharSequence title) {
            return this;
        }

        public Notification build() {
            return new Notification();
        }
    }
}
