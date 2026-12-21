package com.ystream.y_stream

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.widget.RemoteViews
import androidx.core.app.NotificationCompat
import java.net.HttpURLConnection
import java.net.URL
import kotlin.concurrent.thread

class PlaybackService : Service() {
    private val main = Handler(Looper.getMainLooper())
    private var art: Bitmap? = null
    private var artUrl = ""
    private var loadingUrl = ""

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
            ACTION_STOP, ACTION_CLOSE -> {
                PlaybackBridge.emit("stop")
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelf()
                return START_NOT_STICKY
            }
        }
        val title = intent?.getStringExtra(EXTRA_TITLE) ?: lastTitle
        val author = intent?.getStringExtra(EXTRA_AUTHOR) ?: lastAuthor
        val playing = intent?.getBooleanExtra(EXTRA_PLAYING, lastPlaying) ?: lastPlaying
        val thumbnail = intent?.getStringExtra(EXTRA_THUMBNAIL) ?: lastThumbnail
        lastTitle = title
        lastAuthor = author
        lastPlaying = playing
        lastThumbnail = thumbnail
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
        loadArt(thumbnail)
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
        val compact = bindViews(R.layout.notification_playback_compact, title, author, playing)
        val expanded = bindViews(R.layout.notification_playback, title, author, playing)
        return NotificationCompat.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_ystream)
            .setContentTitle(title.ifEmpty { "Y-STREAM" })
            .setContentText(author.ifEmpty { if (playing) "Playing" else "Paused" })
            .setContentIntent(open)
            .setDeleteIntent(serviceIntent(ACTION_CLOSE, 91))
            .setOngoing(playing)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setCategory(NotificationCompat.CATEGORY_TRANSPORT)
            .setColor(0xFFFF2A3A.toInt())
            .setStyle(NotificationCompat.DecoratedCustomViewStyle())
            .setCustomContentView(compact)
            .setCustomBigContentView(expanded)
            .build()
    }

    private fun bindViews(
        layout: Int,
        title: String,
        author: String,
        playing: Boolean,
    ): RemoteViews {
        val views = RemoteViews(packageName, layout)
        views.setTextViewText(R.id.notify_title, title.ifEmpty { "Y-STREAM" })
        views.setTextViewText(
            R.id.notify_author,
            author.ifEmpty { if (playing) "Playing" else "Paused" },
        )
        views.setImageViewResource(
            R.id.notify_play,
            if (playing) R.drawable.ic_notify_pause else R.drawable.ic_notify_play,
        )
        val bitmap = art
        if (bitmap != null) {
            views.setImageViewBitmap(R.id.notify_art, bitmap)
        } else {
            views.setImageViewResource(R.id.notify_art, R.mipmap.ic_launcher)
        }
        views.setOnClickPendingIntent(R.id.notify_previous, serviceIntent(ACTION_PREVIOUS, 11))
        views.setOnClickPendingIntent(R.id.notify_play, serviceIntent(ACTION_PLAY_PAUSE, 12))
        views.setOnClickPendingIntent(R.id.notify_next, serviceIntent(ACTION_NEXT, 13))
        views.setOnClickPendingIntent(R.id.notify_close, serviceIntent(ACTION_CLOSE, 14))
        if (layout == R.layout.notification_playback || layout == R.layout.notification_playback_compact) {
            views.setOnClickPendingIntent(R.id.notify_stop, serviceIntent(ACTION_STOP, 15))
        }
        return views
    }

    private fun serviceIntent(action: String, requestCode: Int): PendingIntent {
        val intent = Intent(this, PlaybackService::class.java).setAction(action)
        return PendingIntent.getService(
            this,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun loadArt(url: String) {
        if (url.isEmpty() || url == artUrl || url == loadingUrl) return
        loadingUrl = url
        thread(name = "ystream-art") {
            val bitmap = download(url)
            main.post {
                if (loadingUrl != url) return@post
                loadingUrl = ""
                if (bitmap == null) return@post
                art = bitmap
                artUrl = url
                val manager = getSystemService(NotificationManager::class.java)
                manager.notify(
                    NOTIFICATION_ID,
                    buildNotification(lastTitle, lastAuthor, lastPlaying),
                )
            }
        }
    }

    private fun download(url: String): Bitmap? {
        var connection: HttpURLConnection? = null
        return try {
            connection = (URL(url).openConnection() as HttpURLConnection).apply {
                connectTimeout = 8000
                readTimeout = 8000
                instanceFollowRedirects = true
            }
            connection.inputStream.use { stream ->
                val decoded = BitmapFactory.decodeStream(stream) ?: return null
                val longest = maxOf(decoded.width, decoded.height)
                if (longest <= 256) {
                    decoded
                } else {
                    val scale = 256f / longest
                    Bitmap.createScaledBitmap(
                        decoded,
                        (decoded.width * scale).toInt().coerceAtLeast(1),
                        (decoded.height * scale).toInt().coerceAtLeast(1),
                        true,
                    )
                }
            }
        } catch (_: Exception) {
            null
        } finally {
            connection?.disconnect()
        }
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
        channel.setShowBadge(false)
        manager.createNotificationChannel(channel)
    }

    companion object {
        const val CHANNEL = "ystream.playback"
        const val NOTIFICATION_ID = 42
        const val ACTION_PLAY_PAUSE = "com.ystream.y_stream.PLAY_PAUSE"
        const val ACTION_NEXT = "com.ystream.y_stream.NEXT"
        const val ACTION_PREVIOUS = "com.ystream.y_stream.PREVIOUS"
        const val ACTION_STOP = "com.ystream.y_stream.STOP"
        const val ACTION_CLOSE = "com.ystream.y_stream.CLOSE"
        const val EXTRA_TITLE = "title"
        const val EXTRA_AUTHOR = "author"
        const val EXTRA_PLAYING = "playing"
        const val EXTRA_THUMBNAIL = "thumbnail"
        private var lastTitle = "Y-STREAM"
        private var lastAuthor = ""
        private var lastPlaying = false
        private var lastThumbnail = ""
    }
}
