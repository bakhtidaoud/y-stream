import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:media_kit/media_kit.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:path_provider/path_provider.dart';

import '../core/constants.dart';
import '../core/getx.dart';
import '../models/video_model.dart';
import 'settings_service.dart';
import 'stream_extractor_service.dart';

enum PlaybackRepeat { off, all, one }

/// Plays a separate audio address beside a video-only picture.
Future<void> attachSeparateAudio(Player player, Uri? audio) async {
  if (audio == null) return;
  if (!audio.isScheme('file') && audio.host.isEmpty) return;
  final platform = player.platform;
  if (platform is! NativePlayer) return;
  try {
    await platform.command(['audio-add', audio.toString()]);
  } catch (error) {
    debugPrint('External audio skipped: $error');
  }
}

class MediaSessionController extends GetxController
    with WidgetsBindingObserver {
  var pictureInPicture = false;

  void setPictureInPicture(bool value) {
    if (pictureInPicture == value) return;
    pictureInPicture = value;
    update();
  }

  MediaSessionController({required this._streams, required this._settings}) {
    WidgetsBinding.instance.addObserver(this);
    _observing = true;
  }

  final StreamExtractorService _streams;
  final SettingsService _settings;

  Player? _player;
  VideoController? _videoController;
  ResolvedPlayback? current;
  bool audioOnly = false;
  int _surfaces = 0;

  bool get surfaceExpanded => _surfaces > 0;
  List<CaptionCue> _cues = const [];
  List<CaptionTrack> captionTracks = const [];
  String? activeCaptionCode;
  List<VideoModel> queue = const [];
  int queueIndex = 0;
  double playbackRate = 1;
  Duration? sleepRemaining;
  bool sleepAtEnd = false;
  bool shuffle = false;
  PlaybackRepeat repeatMode = PlaybackRepeat.off;
  Timer? _sleepTimer;
  StreamSubscription<bool>? _completedSub;
  StreamSubscription<bool>? _playingSub;
  List<int> _shuffleOrder = const [];
  var _advancing = false;
  var _observing = false;
  ResolvedPlayback? _armed;
  var _armedAudio = false;
  var _askedNotification = false;

  bool get hasMedia => current != null;

  bool get hasVideoSource {
    final playback = current;
    if (playback == null) return false;
    if (playingLocalFile && audioOnly) return false;
    return !AppFormat.isLocalAudioPath(playback.playbackUrl.path);
  }

  bool get playingLocalFile {
    final playback = current;
    if (playback == null) return false;
    if (playback.video.localPath.isNotEmpty) return true;
    return playback.playbackUrl.isScheme('file') ||
        playback.playbackUrl.isScheme('content');
  }

  Player get player {
    _ensure();
    return _player!;
  }

  VideoController get videoController {
    _ensure();
    return _videoController!;
  }

  void attachSurface() {
    _surfaces++;
    _notifySurface();
  }

  void detachSurface() {
    if (_surfaces == 0) return;
    _surfaces--;
    _notifySurface();
  }

  void _notifySurface() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (isClosed) return;
      update();
    });
  }

  void arm(ResolvedPlayback playback, {required bool audioOnly}) {
    _armed = playback;
    _armedAudio = audioOnly;
    current = playback;
    this.audioOnly = audioOnly;
    update();
  }

  Future<bool> consumeArmed() async {
    final playback = _armed;
    if (playback == null) return false;
    _armed = null;
    await play(playback, audioOnly: _armedAudio);
    return true;
  }

  /// The video view only appears after a width event. Re-opening a video that
  /// is already decoded never emits that event again, so nudge libmpv once.
  Future<void> revealPicture() async {
    final active = _player;
    if (active == null || audioOnly) return;
    final width = active.state.width ?? 0;
    final height = active.state.height ?? 0;
    if (width <= 0 || height <= 0) return;
    final platform = active.platform;
    if (platform is! NativePlayer) return;
    try {
      await platform.setProperty('video-rotate', '90');
      await platform.setProperty('video-rotate', '0');
    } catch (error) {
      debugPrint('Picture refresh skipped: $error');
    }
  }

  Future<void> play(
    ResolvedPlayback playback, {
    required bool audioOnly,
  }) async {
    _ensure();
    final localKey = _localKey(playback);
    if (audioOnly && localKey != null) {
      try {
        await _ensureLocalQueue(playback, localKey);
      } catch (error) {
        debugPrint('Local queue scan skipped: $error');
      }
    }
    current = playback;
    this.audioOnly = audioOnly;
    final queued = _indexForPlayback(playback);
    if (queued >= 0) queueIndex = queued;
    _cues = const [];
    captionTracks = const [];
    activeCaptionCode = null;
    final url = audioOnly
        ? (playback.audioUrl ?? playback.playbackUrl)
        : playback.playbackUrl;
    if (!url.isScheme('file') &&
        !url.isScheme('content') &&
        url.host.isEmpty) {
      throw StateError('This video cannot be played right now.');
    }
    update();
    await player.open(
      Media(
        url.toString(),
        httpHeaders: url.isScheme('file') || url.isScheme('content')
            ? const {}
            : AppConstants.streamHeaders,
      ),
    );
    if (!audioOnly && !playback.playbackIncludesAudio) {
      await attachSeparateAudio(player, playback.audioUrl);
    }
    _advancing = false;
    if (playbackRate != 1) await player.setRate(playbackRate);
    await _syncNotification();
    if (playback.playbackUrl.isScheme('file') ||
        playback.playbackUrl.isScheme('content') ||
        playback.video.localPath.isNotEmpty) {
      return;
    }
    final videoId = playback.video.id;
    try {
      final tracks = await _streams.captionTracks(videoId);
      if (current?.video.id != videoId) return;
      captionTracks = tracks;
      final language = _settings.captionLanguage.toLowerCase();
      CaptionTrack? match;
      for (final track in tracks) {
        if (track.code.toLowerCase().startsWith(language)) {
          match = track;
          break;
        }
      }
      if (match != null) {
        activeCaptionCode = match.code;
        _cues = await _streams.loadCaptions(videoId, language: match.code);
      }
      if (current?.video.id != videoId) return;
      update();
    } catch (error) {
      debugPrint('Caption load skipped: $error');
    }
  }

  Future<void> playUri(
    Uri url, {
    required bool audioOnly,
    Duration? position,
    Uri? companionAudio,
  }) async {
    _ensure();
    if (!url.isScheme('file') &&
        !url.isScheme('content') &&
        url.host.isEmpty) {
      throw StateError('This video cannot be played right now.');
    }
    this.audioOnly = audioOnly;
    final resume = position ?? player.state.position;
    final wasPlaying = player.state.playing;
    _advancing = true;
    try {
      await player.open(
        Media(url.toString(), httpHeaders: AppConstants.streamHeaders),
      );
      if (!audioOnly) await attachSeparateAudio(player, companionAudio);
    } finally {
      _advancing = false;
    }
    if (resume > Duration.zero) await player.seek(resume);
    if (playbackRate != 1) await player.setRate(playbackRate);
    if (!wasPlaying) await player.pause();
    update();
    await _syncNotification();
  }

  Future<void> setPresentation({required bool audioOnly}) async {
    final playback = current;
    if (playback == null || this.audioOnly == audioOnly) return;
    if (!audioOnly && !hasVideoSource) return;
    final url = audioOnly
        ? (playback.audioUrl ?? playback.playbackUrl)
        : playback.playbackUrl;
    await playUri(
      url,
      audioOnly: audioOnly,
      companionAudio: audioOnly || playback.playbackIncludesAudio
          ? null
          : playback.audioUrl,
    );
  }

  Future<void> openItem(VideoModel item) async {
    final index = queue.indexWhere((entry) => _sameTrack(entry, item));
    if (index >= 0 && item.localPath.isNotEmpty) {
      await playQueueIndex(index);
      return;
    }
    if (_advancing) return;
    _advancing = true;
    try {
      final resolved = await _streams.resolve(
        item.id,
        maxHeight: _settings.preferredHeight,
      );
      await play(resolved, audioOnly: audioOnly);
    } finally {
      _advancing = false;
    }
  }

  Future<void> playQueueIndex(int index) async {
    if (_advancing) return;
    _advancing = true;
    try {
      await _startQueueIndex(index);
    } catch (error) {
      debugPrint('Queue item failed: $error');
    } finally {
      _advancing = false;
    }
  }

  Future<void> skipNext() async {
    final next = _upcomingIndex(fromUser: true);
    if (next == null || next >= queue.length) return;
    await playQueueIndex(next);
  }

  Future<void> skipPrevious() async {
    final player = _player;
    if (player != null && player.state.position > const Duration(seconds: 3)) {
      await seek(Duration.zero);
      return;
    }
    final previous = _earlierIndex();
    if (previous == null || previous >= queue.length) {
      await seek(Duration.zero);
      return;
    }
    await playQueueIndex(previous);
  }

  void removeQueueItem(VideoModel item) {
    final index = queue.indexWhere((entry) => _sameTrack(entry, item));
    if (index < 0) return;
    final removingCurrent = index == queueIndex;
    final items = List<VideoModel>.from(queue)..removeAt(index);
    if (items.isEmpty) {
      unawaited(close());
      return;
    }
    queue = items;
    if (!removingCurrent && index < queueIndex) queueIndex -= 1;
    if (queueIndex >= queue.length) queueIndex = queue.length - 1;
    _shuffleOrder = const [];
    if (shuffle) _ensureShuffleOrder();
    update();
    if (removingCurrent) unawaited(playQueueIndex(queueIndex));
  }

  void moveQueueItem(int from, int to) {
    if (from < 0 || from >= queue.length || to < 0 || to >= queue.length) {
      return;
    }
    if (from == to) return;
    final target = to;
    final current = queue[queueIndex];
    final items = List<VideoModel>.from(queue);
    final moved = items.removeAt(from);
    items.insert(target, moved);
    queue = items;
    final nextIndex = queue.indexWhere((entry) => _sameTrack(entry, current));
    queueIndex = nextIndex < 0 ? 0 : nextIndex;
    _shuffleOrder = const [];
    if (shuffle) _ensureShuffleOrder();
    update();
  }

  void toggleShuffle() {
    shuffle = !shuffle;
    _shuffleOrder = const [];
    if (shuffle) _ensureShuffleOrder();
    update();
  }

  void cycleRepeat() {
    repeatMode = switch (repeatMode) {
      PlaybackRepeat.off => PlaybackRepeat.all,
      PlaybackRepeat.all => PlaybackRepeat.one,
      PlaybackRepeat.one => PlaybackRepeat.off,
    };
    update();
  }

  Future<void> setCaptions(String? languageCode) async {
    final videoId = current?.video.id;
    if (videoId == null) return;
    activeCaptionCode = languageCode;
    if (languageCode == null || languageCode.isEmpty) {
      _cues = const [];
      update();
      return;
    }
    try {
      _cues = await _streams.loadCaptions(videoId, language: languageCode);
    } catch (error) {
      debugPrint('Caption switch failed: $error');
      _cues = const [];
    }
    if (current?.video.id != videoId) return;
    update();
  }

  String? get sleepLabel {
    if (sleepAtEnd) return 'End of video';
    final left = sleepRemaining;
    if (left == null) return null;
    final minutes = left.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = left.inSeconds.remainder(60).toString().padLeft(2, '0');
    final hours = left.inHours;
    if (hours > 0) return '$hours:$minutes:$seconds';
    return '$minutes:$seconds';
  }

  Future<void> setPlaybackRate(double value) async {
    playbackRate = value;
    if (_player != null) await _player!.setRate(value);
    update();
  }

  void setSleep(Duration? length, {bool endOfVideo = false}) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    sleepAtEnd = endOfVideo && length == null;
    sleepRemaining = endOfVideo ? null : length;
    if (length != null && length > Duration.zero) {
      _sleepTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        final left = sleepRemaining;
        if (left == null) return;
        final next = left - const Duration(seconds: 1);
        if (next <= Duration.zero) {
          _sleepTimer?.cancel();
          _sleepTimer = null;
          sleepRemaining = null;
          sleepAtEnd = false;
          unawaited(pause());
        } else {
          sleepRemaining = next;
        }
        update();
      });
    }
    update();
  }

  bool takeSleepAtEnd() {
    if (!sleepAtEnd) return false;
    sleepAtEnd = false;
    update();
    return true;
  }

  Future<void> setVolume(double volume) async {
    await player.setVolume(volume.clamp(0, 100).toDouble());
  }

  Future<void> toggle() async {
    await _player?.playOrPause();
    await _syncNotification();
  }

  Future<void> pause() async {
    await _player?.pause();
    await _syncNotification();
  }

  Future<void> handleNotificationAction(String action) async {
    switch (action) {
      case 'playPause':
        await toggle();
      case 'next':
        await skipNext();
        await _syncNotification();
      case 'previous':
        await skipPrevious();
        await _syncNotification();
      case 'stop':
        await close();
    }
  }

  Future<void> seek(Duration position) async {
    await _player?.seek(position);
  }

  void setQueue(List<VideoModel> videos, {required String startId}) {
    queue = List<VideoModel>.from(videos);
    final index = queue.indexWhere((item) => item.id == startId);
    queueIndex = index < 0 ? 0 : index;
    _shuffleOrder = const [];
    if (shuffle) _ensureShuffleOrder();
    update();
  }

  void clearQueue() {
    if (queue.isEmpty && queueIndex == 0) return;
    queue = const [];
    queueIndex = 0;
    _shuffleOrder = const [];
    update();
  }

  Future<void> close() async {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    sleepRemaining = null;
    sleepAtEnd = false;
    playbackRate = 1;
    shuffle = false;
    repeatMode = PlaybackRepeat.off;
    _shuffleOrder = const [];
    current = null;
    audioOnly = false;
    _surfaces = 0;
    _armed = null;
    queue = const [];
    queueIndex = 0;
    _cues = const [];
    captionTracks = const [];
    activeCaptionCode = null;
    await _player?.stop();
    await _hideNotification();
    update();
  }

  String? cueAt(Duration position) {
    var at = position - Duration(milliseconds: _settings.captionOffsetMs);
    if (at < Duration.zero) at = Duration.zero;
    for (final cue in _cues) {
      if (at >= cue.start && at < cue.end) return cue.text;
    }
    return null;
  }

  Future<void> disposePlayer() async {
    if (_observing) {
      WidgetsBinding.instance.removeObserver(this);
      _observing = false;
    }
    _sleepTimer?.cancel();
    _sleepTimer = null;
    await _completedSub?.cancel();
    _completedSub = null;
    await _playingSub?.cancel();
    _playingSub = null;
    await _hideNotification();
    final player = _player;
    _player = null;
    _videoController = null;
    if (player != null) await player.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final player = _player;
    if (player == null || current == null) return;
    if (!_settings.backgroundAudio) {
      if (state == AppLifecycleState.paused && player.state.playing) {
        unawaited(pause());
      }
      return;
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      unawaited(_syncNotification());
    }
  }

  void _ensure() {
    if (_player != null && _videoController != null) return;
    final player = Player();
    _player = player;
    _videoController = VideoController(
      player,
      configuration: const VideoControllerConfiguration(
        enableHardwareAcceleration: false,
      ),
    );
    _completedSub = player.stream.completed.listen((done) {
      if (done) unawaited(_onCompleted());
    });
    _playingSub = player.stream.playing.listen((_) {
      unawaited(_syncNotification());
    });
  }

  Future<void> _syncNotification() async {
    final playback = current;
    final player = _player;
    if (playback == null || player == null) {
      await _hideNotification();
      return;
    }
    if (!Platform.isAndroid) return;
    try {
      if (!_askedNotification) {
        _askedNotification = true;
        await Permission.notification.request();
      }
      await const MethodChannel(AppConstants.sessionChannel)
          .invokeMethod<void>('showPlayback', {
            'title': playback.video.title,
            'author': playback.video.author,
            'playing': player.state.playing,
            'thumbnail': playback.video.thumbnailUrl,
          });
    } catch (error) {
      debugPrint('Playback notification skipped: $error');
    }
  }

  Future<void> _hideNotification() async {
    if (!Platform.isAndroid) return;
    try {
      await const MethodChannel(AppConstants.sessionChannel)
          .invokeMethod<void>('hidePlayback');
    } catch (error) {
      debugPrint('Playback notification hide skipped: $error');
    }
  }

  Future<void> _onCompleted() async {
    if (_advancing || current == null) return;
    final player = _player;
    if (player == null) return;
    final duration = player.state.duration;
    final position = player.state.position;
    if (duration <= Duration.zero) return;
    if (position.inMilliseconds < duration.inMilliseconds - 1500) return;
    _advancing = true;
    try {
      if (takeSleepAtEnd()) {
        await pause();
        return;
      }
      if (repeatMode == PlaybackRepeat.one) {
        await seek(Duration.zero);
        await player.play();
        return;
      }
      final next = _upcomingIndex(fromUser: false);
      if (next == null) return;
      await _startQueueIndex(next);
    } catch (error) {
      debugPrint('Playback advance failed: $error');
    } finally {
      _advancing = false;
    }
  }

  int? _upcomingIndex({required bool fromUser}) {
    if (queue.isEmpty) return null;
    if (!fromUser && repeatMode == PlaybackRepeat.one) return queueIndex;
    if (shuffle) {
      _ensureShuffleOrder();
      final place = _shuffleOrder.indexOf(queueIndex);
      if (place >= 0 && place + 1 < _shuffleOrder.length) {
        return _shuffleOrder[place + 1];
      }
      if (repeatMode != PlaybackRepeat.all) return null;
      final others = <int>[
        for (var index = 0; index < queue.length; index++)
          if (index != queueIndex) index,
      ]..shuffle();
      if (others.isEmpty) return queueIndex;
      _shuffleOrder = [...others, queueIndex];
      return others.first;
    }
    final next = queueIndex + 1;
    if (next < queue.length) return next;
    if (repeatMode == PlaybackRepeat.all) return 0;
    return null;
  }

  int? _earlierIndex() {
    if (queue.isEmpty) return null;
    if (shuffle) {
      _ensureShuffleOrder();
      final place = _shuffleOrder.indexOf(queueIndex);
      if (place > 0) return _shuffleOrder[place - 1];
      if (repeatMode == PlaybackRepeat.all && _shuffleOrder.isNotEmpty) {
        return _shuffleOrder.last;
      }
      return null;
    }
    if (queueIndex > 0) return queueIndex - 1;
    if (repeatMode == PlaybackRepeat.all) return queue.length - 1;
    return null;
  }

  void _ensureShuffleOrder() {
    if (!shuffle || queue.isEmpty) {
      _shuffleOrder = const [];
      return;
    }
    if (_shuffleOrder.length == queue.length &&
        _shuffleOrder.contains(queueIndex)) {
      return;
    }
    final rest = <int>[
      for (var index = 0; index < queue.length; index++)
        if (index != queueIndex) index,
    ]..shuffle();
    _shuffleOrder = [queueIndex, ...rest];
  }

  Future<void> _startQueueIndex(int index) async {
    if (index < 0 || index >= queue.length) return;
    final item = queue[index];
    if (item.localPath.isNotEmpty) {
      final file = File(item.localPath);
      if (!file.existsSync()) {
        final items = List<VideoModel>.from(queue)..removeAt(index);
        queue = items;
        if (queueIndex >= queue.length) queueIndex = queue.length - 1;
        _shuffleOrder = const [];
        if (shuffle && queue.isNotEmpty) _ensureShuffleOrder();
        update();
        if (queue.isEmpty) {
          await close();
          return;
        }
        final fallback = index >= queue.length ? queue.length - 1 : index;
        await _startQueueIndex(fallback);
        return;
      }
      final uri = Uri.file(item.localPath);
      await play(
        ResolvedPlayback(
          video: item,
          playbackUrl: uri,
          playbackIncludesAudio: true,
          audioUrl: uri,
          qualities: const [],
        ),
        audioOnly: true,
      );
      return;
    }
    final resolved = await _streams.resolve(
      item.id,
      maxHeight: _settings.preferredHeight,
    );
    await play(resolved, audioOnly: audioOnly);
  }

  Future<void> _ensureLocalQueue(ResolvedPlayback playback, String path) async {
    final existing = queue.indexWhere(
      (item) =>
          item.localPath.isNotEmpty &&
          (_samePath(item.localPath, path) || item.id == playback.video.id),
    );
    if (existing >= 0) {
      queueIndex = existing;
      return;
    }
    final files = await _scanLocalAudio();
    final tracks = <VideoModel>[];
    var found = false;
    for (final file in files) {
      final same = _samePath(file.path, path);
      if (same) found = true;
      tracks.add(
        same
            ? playback.video.copyWith(localPath: file.path)
            : _trackFromFile(file),
      );
    }
    if (!found) tracks.add(playback.video.copyWith(localPath: path));
    tracks.sort(
      (a, b) => _fileName(a.localPath).compareTo(_fileName(b.localPath)),
    );
    queue = tracks;
    final start = queue.indexWhere((item) => _samePath(item.localPath, path));
    queueIndex = start < 0 ? 0 : start;
    _shuffleOrder = const [];
    if (shuffle) _ensureShuffleOrder();
  }

  Future<List<File>> _scanLocalAudio() async {
    final root = await _downloadDirectory();
    if (!await root.exists()) return const [];
    final files = <File>[];
    await for (final entity in root.list(followLinks: false)) {
      if (entity is! File) continue;
      if (!AppFormat.isLocalAudioPath(entity.path)) continue;
      files.add(entity);
    }
    files.sort((a, b) => _fileName(a.path).compareTo(_fileName(b.path)));
    return files;
  }

  Future<Directory> _downloadDirectory() async {
    final custom = _settings.downloadDirectory;
    if (custom != null && custom.isNotEmpty) {
      final dir = Directory(custom);
      if (await dir.exists()) return dir;
    }
    final docs = await getApplicationDocumentsDirectory();
    return Directory('${docs.path}${Platform.pathSeparator}Y-STREAM');
  }

  VideoModel _trackFromFile(File file) {
    final name = _baseName(file.path);
    final dot = name.lastIndexOf('.');
    final title = dot > 0 ? name.substring(0, dot) : name;
    return VideoModel(
      id: file.path,
      title: title,
      author: 'On this device',
      channelId: '',
      localPath: file.path,
    );
  }

  int _indexForPlayback(ResolvedPlayback playback) {
    final localKey = _localKey(playback);
    if (localKey != null) {
      final local = queue.indexWhere(
        (item) =>
            item.localPath.isNotEmpty &&
            (_samePath(item.localPath, localKey) ||
                item.id == playback.video.id),
      );
      if (local >= 0) return local;
    }
    return queue.indexWhere((item) => item.id == playback.video.id);
  }

  bool _sameTrack(VideoModel a, VideoModel b) {
    if (a.localPath.isNotEmpty && b.localPath.isNotEmpty) {
      return _samePath(a.localPath, b.localPath);
    }
    return a.id == b.id && a.localPath == b.localPath;
  }

  String? _localKey(ResolvedPlayback playback) {
    if (playback.video.localPath.isNotEmpty) return playback.video.localPath;
    if (playback.playbackUrl.isScheme('file')) {
      return playback.playbackUrl.toFilePath();
    }
    if (playback.playbackUrl.isScheme('content')) {
      return playback.playbackUrl.toString();
    }
    return null;
  }

  bool _samePath(String a, String b) {
    if (a.startsWith('content:') || b.startsWith('content:')) return a == b;
    return File(a).absolute.path.toLowerCase() ==
        File(b).absolute.path.toLowerCase();
  }

  String _fileName(String path) => _baseName(path).toLowerCase();

  String _baseName(String path) {
    final normalized = path.replaceAll('\\', '/');
    final index = normalized.lastIndexOf('/');
    if (index < 0 || index + 1 >= normalized.length) return path;
    return normalized.substring(index + 1);
  }
}
