package io.github.pavakpaul.hearsay

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.widget.Toast
import com.ryanheise.audioservice.AudioServicePlugin
import io.flutter.plugin.common.MethodChannel
import java.io.File
import org.json.JSONObject

/** Reads selected text without opening the app: it has no screen and closes at once. */
class SelectionActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val text = intent.getCharSequenceExtra(Intent.EXTRA_PROCESS_TEXT)?.toString()
        if (!text.isNullOrBlank()) {
            if (needsScreen(text)) {
                startActivity(
                    Intent(this, MainActivity::class.java)
                        .setAction(Intent.ACTION_SEND)
                        .putExtra(Intent.EXTRA_TEXT, text)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                )
            } else {
                Toast.makeText(this, R.string.starting, Toast.LENGTH_SHORT).show()
                // Starts the app's code if it isn't running. The message waits until it's ready.
                val engine = AudioServicePlugin.getFlutterEngine(applicationContext)
                MethodChannel(engine.dartExecutor.binaryMessenger, "hearsay/selection").invokeMethod("read", text)
            }
        }
        finish()
    }

    /** The app's screen shows the download of the voice, and a link opens its page. */
    private fun needsScreen(text: String): Boolean {
        val settings = try {
            JSONObject(File(filesDir, "settings.json").readText())
        } catch (e: Exception) {
            JSONObject() // nothing has been chosen yet
        }
        val files = filesDir.list().orEmpty()
        val installed = settings.optString("model", "kokoro-multi-lang-v1_0") in files &&
            (!settings.optBoolean("gpu") || files.any { it.startsWith("gpu-model-") && it.endsWith(".onnx") })
        return !installed || Regex("""https?://\S+""", RegexOption.IGNORE_CASE).matches(text.trim())
    }
}
