package io.github.pavakpaul.hearsay

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.widget.Toast
import com.ryanheise.audioservice.AudioServicePlugin
import io.flutter.plugin.common.MethodChannel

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
                Screen.watch(this, engine.dartExecutor.binaryMessenger)
                MethodChannel(engine.dartExecutor.binaryMessenger, "hearsay/selection").invokeMethod("read", text)
            }
        }
        finish()
    }

    /** The first use shows the download of the voice, and a link opens its page. */
    private fun needsScreen(text: String): Boolean {
        val installed = filesDir.list()?.any { it.startsWith("kokoro-") && !it.endsWith(".partial") } ?: false
        return !installed || Regex("""https?://\S+""").matches(text.trim())
    }
}
