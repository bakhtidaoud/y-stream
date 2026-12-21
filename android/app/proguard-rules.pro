# Keep app entry points used by the manifest and the media notification.
-keep class com.ystream.y_stream.** { *; }

# FFmpeg and libmpv load native code through JNI.
-keep class com.antonkarpenko.ffmpegkit.** { *; }
-dontwarn com.antonkarpenko.ffmpegkit.**
-keep class com.alexmercerind.** { *; }
-dontwarn com.alexmercerind.**

# Flutter embedding and plugin registration.
-keep class io.flutter.** { *; }
-dontwarn io.flutter.embedding.**
