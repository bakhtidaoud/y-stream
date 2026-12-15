package com.ystream.y_stream

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import android.webkit.CookieManager
import androidx.core.app.NotificationCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        CookieManager.getInstance().setAcceptCookie(true)
        ensureDownloadChannel()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.ystream/session",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "readCookies" -> result.success(readSessionCookies())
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
