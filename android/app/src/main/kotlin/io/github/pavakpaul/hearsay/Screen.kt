package io.github.pavakpaul.hearsay

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.PowerManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Tells the app's code when the screen turns on or off. */
object Screen : BroadcastReceiver() {
    private var channel: MethodChannel? = null

    fun watch(context: Context, messenger: BinaryMessenger) {
        val app = context.applicationContext
        if (channel == null) {
            val changes = IntentFilter(Intent.ACTION_SCREEN_ON).apply { addAction(Intent.ACTION_SCREEN_OFF) }
            app.registerReceiver(this, changes) // Only Android itself can send these.
        }
        channel = MethodChannel(messenger, "hearsay/screen").apply {
            setMethodCallHandler { call, result ->
                if (call.method == "isOn") {
                    result.success(app.getSystemService(PowerManager::class.java).isInteractive)
                } else {
                    result.notImplemented()
                }
            }
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        channel?.invokeMethod("changed", intent.action == Intent.ACTION_SCREEN_ON)
    }
}
