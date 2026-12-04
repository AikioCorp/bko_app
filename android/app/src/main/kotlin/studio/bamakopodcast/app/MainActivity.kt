package studio.bamakopodcast.app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import android.app.PictureInPictureParams
import android.content.Intent
import android.content.res.Configuration
import android.content.pm.PackageManager
import android.util.Rational
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import com.ryanheise.audioservice.AudioServiceActivity

class MainActivity : AudioServiceActivity() {
    private var hostedPlaying = false
    private var videoChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        videoChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger,
            "studio.bamakopodcast.app/video").also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method == "setHostedPlayback") {
                    hostedPlaying = call.arguments == true
                    if (hostedPlaying) {
                        val intent = Intent(this, HostedVideoService::class.java)
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(intent)
                        else startService(intent)
                    } else {
                        stopService(Intent(this, HostedVideoService::class.java))
                    }
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && supportsPip()) {
                        setPictureInPictureParams(pipParams())
                    }
                    result.success(null)
                } else result.notImplemented()
            }
        }
    }

    private fun supportsPip(): Boolean = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
        packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)

    private fun pipParams(): PictureInPictureParams {
        val builder = PictureInPictureParams.Builder().setAspectRatio(Rational(16, 9))
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) builder.setAutoEnterEnabled(hostedPlaying)
        return builder.build()
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (hostedPlaying && supportsPip() && Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            enterPictureInPictureMode(pipParams())
        }
    }

    override fun onPictureInPictureModeChanged(inPip: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(inPip, newConfig)
        videoChannel?.invokeMethod("pipChanged", inPip)
    }

    override fun onDestroy() {
        stopService(Intent(this, HostedVideoService::class.java))
        super.onDestroy()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createNotificationChannel()
    }

    private fun createNotificationChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channelId = "bamako_podcast_channel"
            val channelName = "Bamako Podcast"
            val channelDescription = "Notifications des émissions, nouveaux épisodes et studio"
            val importance = NotificationManager.IMPORTANCE_HIGH
            val channel = NotificationChannel(channelId, channelName, importance).apply {
                description = channelDescription
                enableVibration(true)
            }
            val notificationManager = getSystemService(NotificationManager::class.java)
            notificationManager?.createNotificationChannel(channel)
        }
    }
}
