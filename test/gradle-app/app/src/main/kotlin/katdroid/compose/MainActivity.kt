package katdroid.compose

import android.os.Bundle
import android.util.Log
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.ui.Modifier
import katdroid.Answer

/** Shows what the Haskell library answers. */
class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val answer = "katdroid_answer(0) = ${Answer.answer(0)}"
        Log.i("katdroid", answer)
        setContent {
            MaterialTheme { Text(answer, Modifier.safeDrawingPadding()) }
        }
    }
}
