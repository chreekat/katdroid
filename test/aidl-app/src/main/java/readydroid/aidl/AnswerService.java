package readydroid.aidl;

import android.app.Service;
import android.content.Intent;
import android.net.Uri;
import android.os.IBinder;
import android.os.RemoteException;

/** Answers the activity from another process. */
public class AnswerService extends Service {
    private final IAnswer.Stub answers = new IAnswer.Stub() {
        @Override
        public void ask(Uri question, IListener listener) throws RemoteException {
            listener.answered(Integer.parseInt(question.getLastPathSegment()) + 42);
        }
    };

    @Override
    public IBinder onBind(Intent intent) {
        return answers;
    }
}
