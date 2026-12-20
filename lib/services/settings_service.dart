import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/getx.dart';
import '../core/l10n.dart';

enum PlaybackPreference { auto, p1080, p720, audioOnly }

enum DownloadPreference { bestMp4, audioOnly }

class SettingsService extends GetxController {
  SharedPreferences? _prefs;
  PlaybackPreference playbackPreference = PlaybackPreference.auto;
  DownloadPreference downloadPreference = DownloadPreference.bestMp4;
  bool skipSegmentPrompts = true;
  String captionLanguage = 'en';
  bool backgroundAudio = true;
  String? downloadDirectory;
  double captionFontSize = 18;
  int captionContrast = 1;
  int captionOffsetMs = 0;
  String appLanguage = '';

  bool get languageChosen => appLanguage.isNotEmpty;

  String get languageCode => appLanguage.isEmpty ? 'en' : appLanguage;

  int get preferredHeight {
    return switch (playbackPreference) {
      PlaybackPreference.auto => 2160,
      PlaybackPreference.p1080 => 1080,
      PlaybackPreference.p720 => 720,
      PlaybackPreference.audioOnly => 720,
    };
  }

  Future<void> load() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      playbackPreference = _readPlayback(_prefs);
      downloadPreference = _readDownload(_prefs);
      skipSegmentPrompts = _prefs?.getBool(_skipKey) ?? skipSegmentPrompts;
      captionLanguage = _prefs?.getString(_captionKey) ?? captionLanguage;
      backgroundAudio = _prefs?.getBool(_audioKey) ?? backgroundAudio;
      downloadDirectory = _prefs?.getString(_directoryKey);
      captionFontSize = _prefs?.getDouble(_fontKey) ?? captionFontSize;
      captionContrast = _prefs?.getInt(_contrastKey) ?? captionContrast;
      captionOffsetMs = _prefs?.getInt(_offsetKey) ?? captionOffsetMs;
      appLanguage = L10n.normalize(_prefs?.getString(_languageKey));
    } catch (error) {
      debugPrint('Settings unavailable: $error');
    }
    update();
  }

  Future<void> setPlaybackPreference(PlaybackPreference value) async {
    playbackPreference = value;
    await _prefs?.setString(_playbackKey, value.name);
    update();
  }

  Future<void> setDownloadPreference(DownloadPreference value) async {
    downloadPreference = value;
    await _prefs?.setString(_downloadKey, value.name);
    update();
  }

  Future<void> setSkipSegmentPrompts(bool value) async {
    skipSegmentPrompts = value;
    await _prefs?.setBool(_skipKey, value);
    update();
  }

  Future<void> setCaptionFontSize(double value) async {
    captionFontSize = value;
    await _prefs?.setDouble(_fontKey, value);
    update();
  }

  Future<void> setCaptionContrast(int value) async {
    var next = value;
    if (next < 0) next = 0;
    if (next > 2) next = 2;
    captionContrast = next;
    await _prefs?.setInt(_contrastKey, captionContrast);
    update();
  }

  Future<void> setCaptionOffsetMs(int value) async {
    var steps = (value / 500).round() * 500;
    if (steps < -2000) steps = -2000;
    if (steps > 2000) steps = 2000;
    captionOffsetMs = steps;
    await _prefs?.setInt(_offsetKey, captionOffsetMs);
    update();
  }

  Future<void> setCaptionLanguage(String value) async {
    captionLanguage = value.trim().isEmpty ? 'en' : value.trim();
    await _prefs?.setString(_captionKey, captionLanguage);
    update();
  }

  Future<void> setBackgroundAudio(bool value) async {
    backgroundAudio = value;
    await _prefs?.setBool(_audioKey, value);
    update();
  }

  Future<void> setAppLanguage(String value) async {
    final next = L10n.normalize(value);
    if (next.isEmpty) return;
    appLanguage = next;
    await _prefs?.setString(_languageKey, next);
    update();
  }

  Future<void> setDownloadDirectory(String? value) async {
    downloadDirectory = value;
    if (value == null || value.isEmpty) {
      await _prefs?.remove(_directoryKey);
    } else {
      await _prefs?.setString(_directoryKey, value);
    }
    update();
  }

  PlaybackPreference _readPlayback(SharedPreferences? prefs) {
    final stored = prefs?.getString(_playbackKey);
    for (final value in PlaybackPreference.values) {
      if (value.name == stored) return value;
    }
    final legacy = prefs?.getInt(_heightKey);
    if (legacy == 720) return PlaybackPreference.p720;
    if (legacy == 1080) return PlaybackPreference.p1080;
    return PlaybackPreference.auto;
  }

  DownloadPreference _readDownload(SharedPreferences? prefs) {
    final stored = prefs?.getString(_downloadKey);
    for (final value in DownloadPreference.values) {
      if (value.name == stored) return value;
    }
    return DownloadPreference.bestMp4;
  }

  static const _heightKey = 'preferred_height';
  static const _playbackKey = 'playback_preference';
  static const _downloadKey = 'download_preference';
  static const _skipKey = 'skip_segment_prompts';
  static const _captionKey = 'caption_language';
  static const _audioKey = 'background_audio';
  static const _directoryKey = 'download_directory';
  static const _fontKey = 'caption_font_size';
  static const _contrastKey = 'caption_contrast';
  static const _offsetKey = 'caption_offset_ms';
  static const _languageKey = 'app_language';
}
