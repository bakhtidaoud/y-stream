import 'package:material_ui/material_ui.dart';

import '../models/feed_chip_model.dart';

/// Design tokens and endpoints for Y-STREAM.
abstract final class AppColors {
  static const background = Color(0xFF0F0F13);
  static const surface = Color(0xFF16161E);
  static const surfaceRaised = Color(0xFF1C1C26);
  static const border = Color(0x10FFFFFF);
  static const crimson = Color(0xFFFF2A3A);
  static const cyan = Color(0xFF00E5FF);
  static const textPrimary = Color(0xFFF7F7F8);
  static const textSecondary = Color(0xFF9B9BA8);
  static const textMuted = Color(0xFF6E6E7A);
}

abstract final class AppConstants {
  static const appName = 'Y-STREAM';
  static const versionName = '1.0.0';
  static const buildNumber = '1';
  static const versionLabel = '$versionName ($buildNumber)';
  static const sessionChannel = 'com.ystream/session';
  static const sessionCookieKey = 'ystream.session.cookie';
  static const sapisidStorageKey = 'SAPISID';
  static const cookiesStorageKey = 'cookies';
  static const loginInfoStorageKey = 'LOGIN_INFO';
  static const sidStorageKey = 'SID';
  static const hsidStorageKey = 'HSID';
  static const profileCacheKey = 'ystream.profile';
  static const splashAsset = 'assets/animations/splash_animation.json';

  static const youtubeOrigin = 'https://www.youtube.com';
  static const youtubeWatch = 'https://www.youtube.com/watch?v=';
  static const signInUrl =
      'https://accounts.google.com/ServiceLogin?service=youtube&hl=en&passive=false&continue=https%3A%2F%2Fwww.youtube.com%2F';

  /// Public key shipped in YouTube's web client. It identifies the client,
  /// it is not a private credential.
  static const innertubeApiKey = 'AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8';
  static const innertubeClientVersion = '2.20261214.11.00';
  static const innertubeBase = 'https://www.youtube.com/youtubei/v1';

  static const webUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';
  static const mobileWebUserAgent =
      'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  static const streamHeaders = {
    'User-Agent':
        'com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip',
    'Accept': '*/*',
  };

  static const preferredHeights = [2160, 1440, 1080, 720, 480, 360];
  static const defaultHeight = 1080;
}

abstract final class AppCatalog {
  static const feedChips = [
    FeedChipModel(id: 'all', label: 'All'),
    FeedChipModel(id: 'music', label: 'Music', query: 'music'),
    FeedChipModel(id: 'live', label: 'Live', query: 'live', live: true),
    FeedChipModel(id: 'gaming', label: 'Gaming', query: 'gaming'),
    FeedChipModel(id: 'news', label: 'News', query: 'news'),
    FeedChipModel(id: 'podcasts', label: 'Podcasts', query: 'podcasts'),
  ];
}

abstract final class AppFormat {
  static String clock(Duration? duration) {
    if (duration == null) return '';
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:$seconds';
    }
    return '$minutes:$seconds';
  }

  static Duration? parseSpokenDuration(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    if (raw.contains(':')) {
      final clock = parseClock(raw);
      if (clock != null) return clock;
    }
    int? unit(List<String> names) {
      final pattern = RegExp(
        '(${names.join('|')})s?',
        caseSensitive: false,
      );
      final match = RegExp(
        r'(\d+)\s*' + pattern.pattern,
        caseSensitive: false,
      ).firstMatch(raw);
      return match == null ? null : int.tryParse(match.group(1)!);
    }

    final hours = unit(['hour', 'heure']);
    final minutes = unit(['minute']);
    final seconds = unit(['second', 'seconde']);
    if (hours == null && minutes == null && seconds == null) return null;
    return Duration(
      hours: hours ?? 0,
      minutes: minutes ?? 0,
      seconds: seconds ?? 0,
    );
  }

  static int? labeledCount(String raw, List<String> labels) {
    final pattern = RegExp(
      r'([\d.,]+)\s*([KMB])?\s*(?:' + labels.join('|') + r')',
      caseSensitive: false,
    );
    final match = pattern.firstMatch(raw);
    if (match == null) return null;
    final suffix = match.group(2);
    return parseCompact('${match.group(1)}${suffix ?? ''}');
  }

  static Duration? parseClock(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final parts = raw.trim().split(':');
    if (parts.isEmpty || parts.length > 3) return null;
    final numbers = <int>[];
    for (final part in parts) {
      final value = int.tryParse(part);
      if (value == null) return null;
      numbers.add(value);
    }
    if (numbers.length == 3) {
      return Duration(
        hours: numbers[0],
        minutes: numbers[1],
        seconds: numbers[2],
      );
    }
    if (numbers.length == 2) {
      return Duration(minutes: numbers[0], seconds: numbers[1]);
    }
    return Duration(seconds: numbers[0]);
  }

  static String compactCount(int? value) {
    if (value == null) return '';
    return _compact(value.toDouble());
  }

  static String compactLabel(String? raw) {
    if (raw == null || raw.isEmpty) return '';
    return raw;
  }

  static int parseCompact(String? raw) {
    if (raw == null) return 0;
    final cleaned = raw.replaceAll(',', '').trim();
    final match = RegExp(
      r'([\d.]+)\s*([KMB])?',
      caseSensitive: false,
    ).firstMatch(cleaned);
    if (match == null) return int.tryParse(cleaned) ?? 0;
    final number = double.tryParse(match.group(1)!) ?? 0;
    switch (match.group(2)?.toUpperCase()) {
      case 'K':
        return (number * 1000).round();
      case 'M':
        return (number * 1000000).round();
      case 'B':
        return (number * 1000000000).round();
      default:
        return number.round();
    }
  }

  static String bytes(int value) {
    if (value < 1024) return '$value B';
    if (value < 1024 * 1024) return '${(value / 1024).toStringAsFixed(1)} KB';
    if (value < 1024 * 1024 * 1024) {
      return '${(value / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(value / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  static String _compact(double value) {
    String trim(double number, String suffix) {
      final text = number.toStringAsFixed(1);
      return '${text.endsWith('.0') ? text.substring(0, text.length - 2) : text}$suffix';
    }

    if (value >= 1000000000) return trim(value / 1000000000, 'B');
    if (value >= 1000000) return trim(value / 1000000, 'M');
    if (value >= 1000) return trim(value / 1000, 'K');
    return value.round().toString();
  }

  static String friendlyError(Object error) {
    final line = error.toString().split('\n').first;
    return line
        .replaceFirst('Exception: ', '')
        .replaceFirst('StateError: ', '')
        .replaceFirst('HttpException: ', '');
  }

  static String safeFileName(String input) {
    final cleaned = input
        .replaceAll(RegExp(r'[<>:"/\\|?*\u0000]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) return 'video';
    return cleaned.length > 80 ? cleaned.substring(0, 80).trim() : cleaned;
  }

  static const localAudioExtensions = [
    '.mp3',
    '.m4a',
    '.aac',
    '.ogg',
    '.wav',
    '.flac',
    '.opus',
  ];

  static bool isLocalAudioPath(String? path) {
    if (path == null || path.isEmpty) return false;
    final lower = path.toLowerCase();
    for (final extension in localAudioExtensions) {
      if (lower.endsWith(extension)) return true;
    }
    return false;
  }
}
