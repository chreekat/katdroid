package readydroid.aidl;

import android.app.Activity;
import android.content.ComponentName;
import android.content.Intent;
import android.content.ServiceConnection;
import android.net.Uri;
import android.os.Bundle;
import android.os.IBinder;
import android.os.RemoteException;
import android.util.Log;
import android.widget.TextView;

/** Shows what a service in another process answers. */
public class MainActivity extends Activity implements ServiceConnection {
    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        bindService(new Intent(this, AnswerService.class), this, BIND_AUTO_CREATE);
    }

    @Override
    protected void onDestroy() {
        unbindService(this);
        super.onDestroy();
    }

    @Override
    public void onServiceConnected(ComponentName name, IBinder service) {
        try {
            IAnswer.Stub.asInterface(service).ask(Uri.parse("readydroid:///0"), new IListener.Stub() {
                @Override
                public void answered(int answer) {
                    String text = "readydroid_answer(0) = " + answer;
                    // For reading the answer over adb.
                    Log.i("readydroid", text);
                    runOnUiThread(() -> show(text));
                }
            });
        } catch (RemoteException e) {
            throw new RuntimeException(e);
        }
    }

    @Override
    public void onServiceDisconnected(ComponentName name) {}

    private void show(String text) {
        TextView view = new TextView(this);
        view.setText(text);
        view.setFitsSystemWindows(true);
        setContentView(view);
    }
}
