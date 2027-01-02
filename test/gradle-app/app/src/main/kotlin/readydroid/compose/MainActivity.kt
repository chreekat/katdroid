package readydroid.compose

import android.os.Bundle
import android.util.Log
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Modifier
import readydroid.Answer

/** Shows what the Haskell library answers. */
class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val answer = "readydroid_answer(0) = ${Answer.answer(0)}"
        setContent {
            MaterialTheme { Text(answer, Modifier.safeDrawingPadding()) }
            // For reading the answer over adb, once Compose has the text.
            LaunchedEffect(answer) { Log.i("readydroid", answer) }
        }
    }
}
