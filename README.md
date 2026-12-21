<div align="center">

# Y-STREAM

**OLED YouTube player for Android**

Play, browse, and save videos with a dark cinema interface, background audio, and downloads that stay on the device.

<br/>

![Flutter](https://img.shields.io/badge/Flutter-3.50.3-02569B?style=for-the-badge&logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-3.14.3-0175C2?style=for-the-badge&logo=dart&logoColor=white)
![Android](https://img.shields.io/badge/Android-8.0%2B-3DDC84?style=for-the-badge&logo=android&logoColor=white)
![Languages](https://img.shields.io/badge/Languages-EN%20%7C%20FR%20%7C%20AR-FF2A3A?style=for-the-badge)

<br/>

<a href="https://github.com/bakhtidaoud/y-stream/releases/latest/download/Y-STREAM-1.0.1-arm64-v8a.apk">
  <img src="https://img.shields.io/badge/Download-APK-FF2A3A?style=for-the-badge&logo=android&logoColor=white" alt="Download Y-STREAM APK" />
</a>

<br/>
<br/>

`com.ystream.y_stream` · version `1.0.1` · build `2`

</div>

---

## Download

Most phones should install the **arm64-v8a** APK. It is the smallest build for current Android devices.

| Device | APK | Size |
| --- | --- | --- |
| Modern phones and tablets, 64-bit ARM | [Y-STREAM-1.0.1-arm64-v8a.apk](https://github.com/bakhtidaoud/y-stream/releases/download/v1.0.1/Y-STREAM-1.0.1-arm64-v8a.apk) | 36.9 MB |
| Older 32-bit ARM phones | [Y-STREAM-1.0.1-armeabi-v7a.apk](https://github.com/bakhtidaoud/y-stream/releases/download/v1.0.1/Y-STREAM-1.0.1-armeabi-v7a.apk) | 56.3 MB |
| Android emulators and x86_64 devices | [Y-STREAM-1.0.1-x86_64.apk](https://github.com/bakhtidaoud/y-stream/releases/download/v1.0.1/Y-STREAM-1.0.1-x86_64.apk) | 39.7 MB |

All builds are on the [latest release](https://github.com/bakhtidaoud/y-stream/releases/latest).

---

## Overview

Y-STREAM is a Flutter Android app for watching YouTube with an OLED-first layout. The home feed, Shorts, search, account library, and downloads live in one player. Signed-in sessions load the account home, including the topic chips YouTube returns for that account. Playback continues in the notification shade, a mini player, picture-in-picture, and fullscreen.

The interface uses a near-black canvas, raised cards, a crimson accent, and a cyan highlight.

| Token | Color | Role |
| --- | --- | --- |
| Background | `#0F0F13` | App canvas |
| Card | `#16161E` | Surfaces |
| Border | `#10FFFFFF` | Hairline edges |
| Crimson | `#FF2A3A` | Primary accent |
| Cyan | `#00E5FF` | Secondary accent |

---

## Features

### Watch
- Home recommendations, with account chips such as All, Music, and Mix after sign-in
- Shorts feed with the same drawer menu as the other screens
- Search with filters, channels, and playlists
- Video cards show duration, likes, dislikes, and comments
- Player loads comments, related playback, quality, and speed
- Fullscreen playback and an exit control that leaves the video in a mini player
- Picture-in-picture on supported Android devices
- Shared or opened YouTube links open in Y-STREAM for play or download

### Listen
- Background audio with a media notification
- Play, pause, and skip from the notification and the lock screen
- Local music library from audio stored on the phone
- Music player with queue controls

### Save
- Video and audio downloads with pause, resume, cancel, and live status
- Finished files stay listed after the app is closed and opened again
- Separate video and audio streams download together, then mux on the device
- Media is fetched in ranged chunks so a long transfer keeps moving

### Account and language
- Google / YouTube sign-in in an in-app browser
- Session cookies stay in secure storage on the device
- Signed-in home chips come from the YouTube account feed
- First launch asks for English, French, or Arabic
- Settings can change the language later
- Arabic uses a right-to-left layout

---

## Screens

| Tab | What it does |
| --- | --- |
| Home | Account feed when signed in, topic chips, search entry |
| Shorts | Vertical short videos |
| Downloads | Every saved item and the status of each task |
| Account | Profile, library, sign-in, and settings |

The bottom bar stays on those four destinations.

---

## Requirements

| Tool | Version |
| --- | --- |
| Flutter | 3.50.3 |
| Dart | 3.14.3 |
| JDK | 17 |
| Android SDK | API 36 or newer compile SDK |
| Device | Android 8.0 (API 24) or newer |

Gradle is kept on a modest heap. A machine with limited RAM should close other heavy builds before compiling.

---

## Getting started

```bash
flutter pub get
flutter run
```

Release APK:

```bash
flutter build apk --release
```

Split by CPU architecture:

```bash
flutter build apk --release --split-per-abi
```

The debug and profile builds currently sign with the debug keystore. Replace that signing config before distributing a store build.

---

## Project layout

```text
lib/
  main.dart                 App entry, locale, and navigation shell
  core/                     Theme, constants, localization, routing
  models/                   Video, chip, download, and account models
  services/                 Auth, Innertube, streams, downloads, settings
  controllers/              Network and local music state
  ui/screens/               Home, Shorts, player, downloads, account
  ui/widgets/               Cards, chips, mini player, drawer
android/                    Android host, playback service, notifications
test/                       Widget smoke test and YouTube link parser
```

---

## How it works

1. **Session.** Sign-in opens YouTube in a WebView. The app stores the resulting cookies and sends them with Innertube requests.
2. **Feed.** A signed-in home browse asks YouTube for `FEwhat_to_watch`. Topic chips are read from that account response. If the browse payload omits the chip bar, the signed-in YouTube home page is read for the same chips.
3. **Playback.** Stream URLs are resolved for the selected video. The player can hand audio to the Android media session so sound continues while the app is in the background.
4. **Downloads.** Each media URL is requested in ranged chunks. When a video needs a separate audio track, both tracks download at the same time and FFmpeg copies them into one file. Partial files resume from the last saved byte.

---

## Privacy

- Account cookies are stored with Flutter Secure Storage.
- Downloads are written to the folder chosen in Settings, or to the app download directory.
- Y-STREAM does not run its own account server.

---

## Checks

```bash
flutter analyze
flutter test
```

---

## Disclaimer

Y-STREAM is an independent player. It is not affiliated with, endorsed by, or sponsored by YouTube or Google. Use it with content you are allowed to access, and follow the terms that apply to that content.

<div align="center">

**Y-STREAM** · OLED playback for Android

</div>
