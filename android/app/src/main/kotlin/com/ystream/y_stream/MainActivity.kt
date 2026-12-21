package com.ystream.y_stream

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.content.ContentUris
import android.content.Intent
import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import android.util.Rational
import android.provider.MediaStore
import android.provider.Settings
import android.view.WindowManager
import android.webkit.CookieManager
import androidx.core.app.NotificationCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private var pendingLink: String? = null
    private var sessionChannel: MethodChannel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        CookieManager.getInstance().setAcceptCookie(true)
        ensureDownloadChannel()
        pendingLink = linkFrom(intent)
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration,
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        sessionChannel?.invokeMethod("onPip", isInPictureInPictureMode)
    }

    private fun enterPip(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
        val params = PictureInPictureParams.Builder()
            .setAspectRatio(Rational(16, 9))
            .build()
        return enterPictureInPictureMode(params)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val link = linkFrom(intent) ?: return
        pendingLink = link
        sessionChannel?.invokeMethod("onSharedLink", link)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.ystream/session",
        )
        sessionChannel = channel
        PlaybackBridge.channel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "readCookies" -> result.success(readSessionCookies())
                "takeSharedLink" -> {
                    val link = pendingLink
                    pendingLink = null
                    result.success(link)
                }
                "clearCookies" -> CookieManager.getInstance().removeAllCookies {
                    result.success(null)
                }
                "showDownload" -> {
                    val id = call.argument<String>("id")
                    val title = call.argument<String>("title") ?: "Download"
                    val progress = call.argument<Int>("progress") ?: 0
                    val status = call.argument<String>("status") ?: "downloading"
                    if (id.isNullOrEmpty()) {
                        result.error("bad_args", "Missing download id", null)
                    } else {
                        showDownload(id, title, progress, status)
                        result.success(null)
                    }
                }
                "setImeMode" -> {
                    val pan = call.argument<Boolean>("pan") == true
                    window.setSoftInputMode(
                        if (pan) {
                            WindowManager.LayoutParams.SOFT_INPUT_ADJUST_PAN
                        } else {
                            WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE
                        },
                    )
                    result.success(null)
                }
                "openInternetSettings" -> {
                    openInternetSettings()
                    result.success(null)
                }
                "listLocalAudio" -> {
                    Thread {
                        try {
                            val tracks = listLocalAudio()
                            runOnUiThread { result.success(tracks) }
                        } catch (error: Exception) {
                            runOnUiThread {
                                result.error("scan_failed", error.message, null)
                            }
                        }
                    }.start()
                }
                "showPlayback" -> {
                    val title = call.argument<String>("title") ?: "Y-STREAM"
                    val author = call.argument<String>("author") ?: ""
                    val playing = call.argument<Boolean>("playing") == true
                    val thumbnail = call.argument<String>("thumbnail") ?: ""
                    showPlayback(title, author, playing, thumbnail)
                    result.success(null)
                }
                "hidePlayback" -> {
                    stopService(Intent(this, PlaybackService::class.java))
                    result.success(null)
                }
                "enterPip" -> {
                    result.success(enterPip())
                }
                "shareFile" -> {
                    val path = call.argument<String>("path")
                    if (path.isNullOrEmpty()) {
                        result.error("bad_args", "Missing file path", null)
                    } else {
                        shareFile(path)
                        result.success(null)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun showPlayback(
        title: String,
        author: String,
        playing: Boolean,
        thumbnail: String,
    ) {
        val intent = Intent(this, PlaybackService::class.java)
            .putExtra(PlaybackService.EXTRA_TITLE, title)
            .putExtra(PlaybackService.EXTRA_AUTHOR, author)
            .putExtra(PlaybackService.EXTRA_PLAYING, playing)
            .putExtra(PlaybackService.EXTRA_THUMBNAIL, thumbnail)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startForegroundService(intent)
        } else {
            startService(intent)
        }
    }

    private fun linkFrom(intent: Intent?): String? {
        if (intent == null) return null
        return when (intent.action) {
            Intent.ACTION_SEND -> {
                if (intent.type != "text/plain") {
                    null
                } else {
                    intent.getCharSequenceExtra(Intent.EXTRA_TEXT)?.toString()
                }
            }
            Intent.ACTION_VIEW -> intent.dataString
            else -> null
        }
    }

    private fun ensureDownloadChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java)
        val channel = NotificationChannel(
            DOWNLOAD_CHANNEL,
            "Downloads",
            NotificationManager.IMPORTANCE_DEFAULT,
        )
        channel.description = "Download progress and completion"
        manager.createNotificationChannel(channel)
    }

    private fun showDownload(id: String, title: String, progress: Int, status: String) {
        val manager = getSystemService(NotificationManager::class.java)
        val notificationId = id.hashCode()
        if (status == "canceled") {
            manager.cancel(notificationId)
            return
        }
        ensureDownloadChannel()
        val percent = progress.coerceIn(0, 100)
        val complete = status == "completed"
        val failed = status == "failed"
        val paused = status == "paused"
        val text = when {
            complete -> "Download complete"
            failed -> "Download failed"
            paused -> "Paused · $percent%"
            status == "muxing" -> "Saving · $percent%"
            status == "queued" -> "Waiting to start"
            else -> "Downloading · $percent%"
        }
        val open = PendingIntent.getActivity(
            this,
            notificationId,
            Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val builder = NotificationCompat.Builder(this, DOWNLOAD_CHANNEL)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(open)
            .setOnlyAlertOnce(!complete)
            .setOngoing(!complete && !failed && !paused)
            .setAutoCancel(complete || failed)
        if (!complete && !failed && !paused) {
            builder.setProgress(100, percent, status == "queued")
        }
        manager.notify(notificationId, builder.build())
    }

    private fun readSessionCookies(): String {
        val manager = CookieManager.getInstance()
        manager.flush()
        val merged = linkedMapOf<String, String>()
        // YouTube's own SAPISID must win. Google's copy of the same name
        // makes the session proof fail and the account page comes back empty.
        val primary = listOf(
            "https://www.youtube.com",
            "https://m.youtube.com",
            "https://youtube.com",
        )
        val extra = listOf(
            "https://accounts.google.com",
            "https://www.google.com",
        )
        fun absorb(url: String) {
            val raw = manager.getCookie(url) ?: return
            for (part in raw.split(";")) {
                val trimmed = part.trim()
                val separator = trimmed.indexOf('=')
                if (separator <= 0) continue
                val name = trimmed.substring(0, separator)
                if (!merged.containsKey(name)) merged[name] = trimmed
            }
        }
        for (url in primary) absorb(url)
        for (url in extra) absorb(url)
        return merged.values.joinToString("; ")
    }

    private fun openInternetSettings() {
        val intents = listOf(
            Intent(Settings.ACTION_WIFI_SETTINGS),
            Intent(Settings.ACTION_WIRELESS_SETTINGS),
            Intent(Settings.ACTION_SETTINGS),
        )
        for (intent in intents) {
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            if (intent.resolveActivity(packageManager) != null) {
                startActivity(intent)
                return
            }
        }
    }

    private fun listLocalAudio(): List<Map<String, Any?>> {
        val tracks = mutableListOf<Map<String, Any?>>()
        val seen = mutableSetOf<String>()
        val collections = mutableListOf<android.net.Uri>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            collections.add(MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL))
            collections.add(MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_INTERNAL))
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                for (volume in MediaStore.getExternalVolumeNames(this)) {
                    collections.add(MediaStore.Audio.Media.getContentUri(volume))
                }
            }
        } else {
            collections.add(MediaStore.Audio.Media.EXTERNAL_CONTENT_URI)
            collections.add(MediaStore.Audio.Media.INTERNAL_CONTENT_URI)
        }
        val projection = arrayOf(
            MediaStore.Audio.Media._ID,
            MediaStore.Audio.Media.DATA,
            MediaStore.Audio.Media.DISPLAY_NAME,
            MediaStore.Audio.Media.TITLE,
            MediaStore.Audio.Media.ARTIST,
            MediaStore.Audio.Media.ALBUM,
            MediaStore.Audio.Media.DURATION,
            MediaStore.Audio.Media.IS_RINGTONE,
            MediaStore.Audio.Media.IS_NOTIFICATION,
            MediaStore.Audio.Media.IS_ALARM,
        )
        for (collection in collections.distinct()) {
            contentResolver.query(
                collection,
                projection,
                null,
                null,
                "${MediaStore.Audio.Media.TITLE} COLLATE NOCASE ASC",
            )?.use { cursor ->
                val idIndex = cursor.getColumnIndexOrThrow(MediaStore.Audio.Media._ID)
                val dataIndex = cursor.getColumnIndex(MediaStore.Audio.Media.DATA)
                val nameIndex = cursor.getColumnIndex(MediaStore.Audio.Media.DISPLAY_NAME)
                val titleIndex = cursor.getColumnIndex(MediaStore.Audio.Media.TITLE)
                val artistIndex = cursor.getColumnIndex(MediaStore.Audio.Media.ARTIST)
                val albumIndex = cursor.getColumnIndex(MediaStore.Audio.Media.ALBUM)
                val durationIndex = cursor.getColumnIndex(MediaStore.Audio.Media.DURATION)
                val ringtoneIndex = cursor.getColumnIndex(MediaStore.Audio.Media.IS_RINGTONE)
                val notificationIndex = cursor.getColumnIndex(MediaStore.Audio.Media.IS_NOTIFICATION)
                val alarmIndex = cursor.getColumnIndex(MediaStore.Audio.Media.IS_ALARM)
                while (cursor.moveToNext()) {
                    if (ringtoneIndex >= 0 && cursor.getInt(ringtoneIndex) != 0) continue
                    if (notificationIndex >= 0 && cursor.getInt(notificationIndex) != 0) continue
                    if (alarmIndex >= 0 && cursor.getInt(alarmIndex) != 0) continue
                    val id = cursor.getLong(idIndex)
                    val uri = ContentUris.withAppendedId(collection, id).toString()
                    if (!seen.add(uri)) continue
                    val path = if (dataIndex >= 0) cursor.getString(dataIndex) else null
                    val display = if (nameIndex >= 0) cursor.getString(nameIndex) else null
                    val title = if (titleIndex >= 0) cursor.getString(titleIndex) else null
                    val artist = if (artistIndex >= 0) cursor.getString(artistIndex) else null
                    val album = if (albumIndex >= 0) cursor.getString(albumIndex) else null
                    val duration = if (durationIndex >= 0) cursor.getLong(durationIndex) else 0L
                    tracks.add(
                        mapOf(
                            "id" to uri,
                            "uri" to uri,
                            "path" to path,
                            "title" to (title?.takeIf { it.isNotBlank() } ?: display ?: "Track"),
                            "artist" to (artist?.takeIf { it.isNotBlank() && it != "<unknown>" } ?: "On this device"),
                            "album" to (album ?: ""),
                            "durationMs" to duration,
                        ),
                    )
                }
            }
        }
        return tracks
    }

    private fun shareFile(path: String) {
        val file = File(path)
        val uri = FileProvider.getUriForFile(
            this,
            "$packageName.fileprovider",
            file,
        )
        val audio = path.endsWith(".m4a") || path.endsWith(".mp3") || path.endsWith(".aac")
        val intent = Intent(Intent.ACTION_SEND).apply {
            type = if (audio) "audio/*" else "video/*"
            putExtra(Intent.EXTRA_STREAM, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(Intent.createChooser(intent, "Share"))
    }

    companion object {
        private const val DOWNLOAD_CHANNEL = "ystream.downloads"
    }
}
