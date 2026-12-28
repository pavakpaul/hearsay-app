package io.github.pavakpaul.hearsay

import android.content.Intent
import android.content.pm.ApplicationInfo
import android.os.Bundle
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Passes text from the share menu to the app. */
class MainActivity : AudioServiceActivity() {
    private var channel: MethodChannel? = null
    private var waiting: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // Android repeats the last intent when it reopens the app from the recent apps.
        val old = intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (savedInstanceState == null && !old) waiting = textFrom(intent)
        clean(intent)
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // It may go on without the screen, so it can't use this activity.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hearsay/save")
            .setMethodCallHandler(AudioSaver(applicationContext))
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "hearsay/share").apply {
            setMethodCallHandler { call, result ->
                if (call.method == "take") {
                    result.success(waiting)
                    waiting = null
                } else {
                    result.notImplemented()
                }
            }
            // The app may have kept running without its screen, and won't ask by itself.
            if (waiting != null) invokeMethod("arrived", null)
        }
    }

    override fun onNewIntent(intent: Intent) {
        val text = textFrom(intent)
        clean(intent)
        super.onNewIntent(intent)
        waiting = text ?: return
        channel?.invokeMethod("arrived", null) // The app then takes it.
    }

    /** Flutter takes settings from the intent, with which another app could crash this one. */
    private fun clean(intent: Intent) {
        if (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0) return // `flutter run` uses them
        intent.replaceExtras(Bundle())
        intent.data = null
    }

    private fun textFrom(intent: Intent): String? =
        if (intent.action == Intent.ACTION_SEND) intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString() else null
}
