package com.ystream.y_stream

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import androidx.core.app.NotificationCompat

class PlaybackService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onDestroy() {
        stopForeground(STOP_FOREGROUND_REMOVE)
        super.onDestroy()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_PLAY_PAUSE -> PlaybackBridge.emit("playPause")
            ACTION_NEXT -> PlaybackBridge.emit("next")
            ACTION_PREVIOUS -> PlaybackBridge.emit("previous")
            ACTION_STOP -> {
                PlaybackBridge.emit("stop")
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
                return START_NOT_STICKY
            }
        }
        val title = intent?.getStringExtra(EXTRA_TITLE) ?: lastTitle
        val author = intent?.getStringExtra(EXTRA_AUTHOR) ?: lastAuthor
        val playing = intent?.getBooleanExtra(EXTRA_PLAYING, lastPlaying) ?: lastPlaying
        lastTitle = title
        lastAuthor = author
        lastPlaying = playing
        ensureChannel()
        val notification = buildNotification(title, author, playing)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
        return START_STICKY
    }

    private fun buildNotification(
        title: String,
        author: String,
        playing: Boolean,
    ): Notification {
        val open = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        return NotificationCompat.Builder(this, CHANNEL)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title.ifEmpty { "Y-STREAM" })
            .setContentText(author.ifEmpty { if (playing) "Playing" else "Paused" })
            .setContentIntent(open)
            .setOngoing(playing)
            .setOnlyAlertOnce(true)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setCategory(NotificationCompat.CATEGORY_TRANSPORT)
            .addAction(action(ACTION_PREVIOUS, android.R.drawable.ic_media_previous, "Previous"))
            .addAction(
                action(
                    ACTION_PLAY_PAUSE,
                    if (playing) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play,
                    if (playing) "Pause" else "Play",
                ),
            )
            .addAction(action(ACTION_NEXT, android.R.drawable.ic_media_next, "Next"))
            .addAction(action(ACTION_STOP, android.R.drawable.ic_menu_close_clear_cancel, "Stop"))
            .build()
    }

    private fun action(name: String, icon: Int, label: String): NotificationCompat.Action {
        val intent = Intent(this, PlaybackService::class.java).setAction(name)
        val pending = PendingIntent.getService(
            this,
            name.hashCode(),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        return NotificationCompat.Action(icon, label, pending)
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java)
        val channel = NotificationChannel(
            CHANNEL,
            "Playback",
            NotificationManager.IMPORTANCE_LOW,
        )
        channel.description = "Playback controls"
        manager.createNotificationChannel(channel)
    }

    companion object {
        const val CHANNEL = "ystream.playback"
        const val NOTIFICATION_ID = 42
        const val ACTION_PLAY_PAUSE = "com.ystream.y_stream.PLAY_PAUSE"
        const val ACTION_NEXT = "com.ystream.y_stream.NEXT"
        const val ACTION_PREVIOUS = "com.ystream.y_stream.PREVIOUS"
        const val ACTION_STOP = "com.ystream.y_stream.STOP"
        const val EXTRA_TITLE = "title"
        const val EXTRA_AUTHOR = "author"
        const val EXTRA_PLAYING = "playing"
        private var lastTitle = "Y-STREAM"
        private var lastAuthor = ""
        private var lastPlaying = false
    }
}
