package io.github.pavakpaul.hearsay

import android.app.Application
import android.content.ComponentName
import android.content.Intent
import android.content.ServiceConnection
import android.os.IBinder
import com.ryanheise.audioservice.AudioService

/**
 * Keeps the audio service for as long as the app runs. When it is destroyed
 * while a new screen opens, audio_service forgets the app's code for good, and
 * the buttons in the notification do nothing.
 */
class HearsayApplication : Application(), ServiceConnection {
    override fun onCreate() {
        super.onCreate()
        val service = Intent(this, AudioService::class.java).setAction("android.media.browse.MediaBrowserService")
        bindService(service, this, BIND_AUTO_CREATE)
    }

    override fun onServiceConnected(name: ComponentName, binder: IBinder) = Unit

    override fun onServiceDisconnected(name: ComponentName) = Unit
}
