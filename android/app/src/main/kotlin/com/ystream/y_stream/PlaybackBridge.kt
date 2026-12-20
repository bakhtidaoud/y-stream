package com.ystream.y_stream

import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodChannel

object PlaybackBridge {
    private val main = Handler(Looper.getMainLooper())
    var channel: MethodChannel? = null

    fun emit(action: String) {
        main.post {
            channel?.invokeMethod("onPlaybackAction", action)
        }
    }
}
