import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../models/comment_model.dart';
import '../models/video_model.dart';
import 'youtube_mappers.dart';
import 'youtube_session_client.dart';

class ResolvedPlayback {
  const ResolvedPlayback({
    required this.video,
    required this.playbackUrl,
    required this.playbackIncludesAudio,
    required this.qualities,
    this.audioUrl,
    this.downloadVideoUrl,
    this.downloadVideoExtension = 'mp4',
    this.downloadAudioUrl,
    this.downloadAudioExtension = 'm4a',
    this.downloadHeight = 0,
    this.preferredAudioUrl,
    this.downloadQualities = const [],
    this.audioQualities = const [],
    this.transcodeMp3 = false,
    this.audioBitrateKbps = 0,
  });

  final VideoModel video;
  final Uri playbackUrl;
  final bool playbackIncludesAudio;
  final Uri? audioUrl;
  final List<QualityOption> qualities;
  final Uri? downloadVideoUrl;
  final String downloadVideoExtension;
  final Uri? downloadAudioUrl;
  final String downloadAudioExtension;
  final int downloadHeight;
  final Uri? preferredAudioUrl;
  final List<QualityOption> downloadQualities;
  final List<QualityOption> audioQualities;
  final bool transcodeMp3;
  final int audioBitrateKbps;

  bool get needsMux => downloadVideoUrl != null && downloadAudioUrl != null;

  ResolvedPlayback forDownload(QualityOption option) {
    return ResolvedPlayback(
      video: video,
      playbackUrl: playbackUrl,
      playbackIncludesAudio: playbackIncludesAudio,
      qualities: qualities,
      audioUrl: audioUrl,
      downloadVideoUrl: option.url,
      downloadVideoExtension: option.fileExtension,
      downloadAudioUrl: option.includesAudio ? null : downloadAudioUrl,
      downloadAudioExtension: downloadAudioExtension,
      downloadHeight: option.height,
      preferredAudioUrl: preferredAudioUrl,
      downloadQualities: downloadQualities,
      audioQualities: audioQualities,
    );
  }

  ResolvedPlayback forAudio(QualityOption option) {
    return ResolvedPlayback(
      video: video,
      playbackUrl: playbackUrl,
      playbackIncludesAudio: playbackIncludesAudio,
      qualities: qualities,
      audioUrl: option.url,
      downloadVideoUrl: downloadVideoUrl,
      downloadVideoExtension: downloadVideoExtension,
      downloadAudioUrl: option.url,
      downloadAudioExtension: option.fileExtension,
      downloadHeight: downloadHeight,
      preferredAudioUrl: option.url,
      downloadQualities: downloadQualities,
      audioQualities: audioQualities,
      transcodeMp3: option.transcodeMp3,
      audioBitrateKbps: option.bitrateKbps,
    );
  }
}

class StreamExtractorService {
  StreamExtractorService(this._yt, this._http, this._sessionCookie);

  final YoutubeExplode _yt;
  final SessionYoutubeClient _http;
  final String? Function() _sessionCookie;
  Future<void>? _visitorLoad;
  String? _visitorData;

  /// iOS Studio client. It returns direct stream addresses without a signature.
  static final _producer = YoutubeApiClient({
    'context': {
      'client': {
        'clientName': 'IOS_PRODUCER',
        'clientVersion': '0.147.945',
        'deviceMake': 'Apple',
        'deviceModel': 'iPhone16,2',
        'userAgent':
            'com.google.ios.youtubeproducer/0.147.945 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)',
        'osName': 'iPhone',
        'osVersion': '18.3.2.22D82',
        'hl': 'en',
        'gl': 'US',
      },
    },
  }, 'https://www.youtube.com/youtubei/v1/player?prettyPrint=false');

  void _applySession() {
    _http.sessionCookie = _sessionCookie();
  }

  Future<VideoModel> _describe(String videoId, VideoModel? known) async {
    try {
      final video = await _yt.videos.get(videoId);
      final dislikes = await _dislikeCount(videoId);
      return mapVideo(video).copyWith(dislikeCount: dislikes);
    } catch (error) {
      debugPrint('Video details skipped: $error');
      if (known != null && known.id == videoId) return known;
      return VideoModel(
        id: videoId,
        title: known?.title ?? 'Video',
        author: known?.author ?? '',
        channelId: known?.channelId ?? '',
        thumbnailUrl: known?.thumbnailUrl ?? '',
      );
    }
  }

  Future<ResolvedPlayback> resolve(
    String videoId, {
    int maxHeight = 1080,
    VideoModel? known,
  }) async {
    _applySession();
    final manifestFuture = _loadManifest(videoId);
    final model = await _describe(videoId, known);
    final manifest = await manifestFuture;

    final muxed = _bestHeight(
      _h264(
        manifest.muxed.where((item) => _hosted(item.url)).toList(),
        (item) => item.videoCodec,
      ),
      (item) => item.videoResolution.height,
      maxHeight,
    );
    final videoOnly = _bestHeight(
      _h264(
        manifest.videoOnly.where((item) => _hosted(item.url)).toList(),
        (item) => item.videoCodec,
      ),
      (item) => item.videoResolution.height,
      maxHeight,
    );
    final hls = _bestHeight(
      _h264(
        manifest.hls
            .whereType<HlsMuxedStreamInfo>()
            .where((item) => _hosted(item.url))
            .toList(),
        (item) => item.videoCodec,
      ),
      (item) => item.videoResolution.height,
      maxHeight,
    );
    final audioTracks = manifest.audioOnly
        .where((item) => _hosted(item.url))
        .toList();
    final audio = _portableAudio(audioTracks) ?? _bestAudio(audioTracks);
    final savedAudio = _portableAudio(audioTracks) ?? audio;

    final playable = await _choosePlayable(
      withAudio: [
        if (model.isLive && hls != null) hls.url,
        if (muxed != null) muxed.url,
        if (hls != null) hls.url,
      ],
      videoOnly: _urlsByHeight(
        _h264(
          manifest.videoOnly.where((item) => _hosted(item.url)).toList(),
          (item) => item.videoCodec,
        ),
        maxHeight,
      ),
      audio: audio?.url,
    );
    final playbackUrl = playable.url;
    final includesAudio = playable.includesAudio;

    final qualities = _qualities(manifest);
    final downloadVideoUrl = playbackUrl;
    final downloadVideoExtension = _extensionFromUrl(playbackUrl);
    final downloadAudioUrl = includesAudio ? null : savedAudio?.url;
    final downloadHeight =
        videoOnly?.videoResolution.height ??
        muxed?.videoResolution.height ??
        0;

    return ResolvedPlayback(
      video: model,
      playbackUrl: playbackUrl,
      playbackIncludesAudio: includesAudio,
      audioUrl: audio?.url,
      qualities: qualities,
      downloadVideoUrl: downloadVideoUrl,
      downloadVideoExtension: downloadVideoExtension,
      downloadAudioUrl: downloadAudioUrl,
      downloadAudioExtension: savedAudio == null
          ? 'm4a'
          : _extensionOf(savedAudio.container.name),
      downloadHeight: downloadHeight,
      preferredAudioUrl: savedAudio?.url,
      downloadQualities: _downloadQualities(manifest),
      audioQualities: _audioQualities(manifest, model.duration),
    );
  }

  /// Lightweight vertical playback for a Short. Prefers a muxed stream near
  /// 720p so the file already contains audio and starts quickly.
  Future<ResolvedPlayback> resolveShort(
    String videoId, {
    VideoModel? known,
  }) async {
    _applySession();
    final manifestFuture = _loadManifest(videoId);
    final model = await _describe(videoId, known);
    final manifest = await manifestFuture;
    final audioTracks = manifest.audioOnly
        .where((item) => _hosted(item.url))
        .toList();
    final audio = _portableAudio(audioTracks) ?? _bestAudio(audioTracks);
    final savedAudio = audio;
    final muxed = _pickShort(
      _h264(
        manifest.muxed.where((item) => _hosted(item.url)).toList(),
        (item) => item.videoCodec,
      ),
      (item) => item.videoResolution,
      (a, b) => b.bitrate.compareTo(a.bitrate),
    );
    final hls = _pickShort(
      _h264(
        manifest.hls
            .whereType<HlsMuxedStreamInfo>()
            .where((item) => _hosted(item.url))
            .toList(),
        (item) => item.videoCodec,
      ),
      (item) => item.videoResolution,
      (a, b) => b.bitrate.compareTo(a.bitrate),
    );
    final videoOnly = _pickShort(
      _h264(
        manifest.videoOnly.where((item) => _hosted(item.url)).toList(),
        (item) => item.videoCodec,
      ),
      (item) => item.videoResolution,
      (a, b) => b.bitrate.compareTo(a.bitrate),
      target: 1080,
    );

    final playable = await _choosePlayable(
      withAudio: [
        if (muxed != null) muxed.url,
        if (hls != null) hls.url,
      ],
      videoOnly: [
        if (videoOnly != null) videoOnly.url,
      ],
      audio: audio?.url,
    );
    final playbackUrl = playable.url;
    final includesAudio = playable.includesAudio;
    final downloadVideoUrl = playbackUrl;
    final downloadVideoExtension = _extensionFromUrl(playbackUrl);
    final downloadAudioUrl = includesAudio ? null : savedAudio?.url;
    final downloadHeight = videoOnly?.videoResolution.height ?? 0;

    return ResolvedPlayback(
      video: model,
      playbackUrl: playbackUrl,
      playbackIncludesAudio: includesAudio,
      audioUrl: audio?.url,
      qualities: _qualities(manifest),
      downloadVideoUrl: downloadVideoUrl,
      downloadVideoExtension: downloadVideoExtension,
      downloadAudioUrl: downloadAudioUrl,
      downloadAudioExtension: savedAudio == null
          ? 'm4a'
          : _extensionOf(savedAudio.container.name),
      downloadHeight: downloadHeight,
      preferredAudioUrl: savedAudio?.url,
      downloadQualities: _downloadQualities(manifest),
      audioQualities: _audioQualities(manifest, model.duration),
    );
  }

  Future<List<CaptionTrack>> captionTracks(String videoId) async {
    try {
      final manifest = await _yt.videos.closedCaptions.getManifest(videoId);
      final vtt = manifest.tracks
          .where((track) => track.format.formatCode == 'vtt')
          .toList();
      final source = vtt.isNotEmpty ? vtt : manifest.tracks.toList();
      final seen = <String>{};
      return [
        for (final track in source)
          if (seen.add(track.language.code.toLowerCase()))
            CaptionTrack(code: track.language.code, name: track.language.name),
      ];
    } catch (error) {
      debugPrint('Caption tracks unavailable: $error');
      return const [];
    }
  }

  Future<int?> dislikeCount(String videoId) => _dislikeCount(videoId);

  Future<CommentFeed> commentPage(String videoId) async {
    try {
      final video = await _yt.videos.get(videoId);
      // ignore: deprecated_member_use
      final page = await _yt.videos.commentsClient.getComments(video);
      if (page == null || page.isEmpty) {
        return const CommentFeed([]);
      }
      return CommentFeed(_mapComments(page), page);
    } catch (error) {
      debugPrint('Comment fallback unavailable: $error');
      return const CommentFeed([]);
    }
  }

  Future<List<CaptionCue>> loadCaptions(
    String videoId, {
    String language = 'en',
  }) async {
    try {
      final manifest = await _yt.videos.closedCaptions.getManifest(videoId);
      final vtt = manifest.tracks
          .where((track) => track.format.formatCode == 'vtt')
          .toList();
      final tracks = vtt.isNotEmpty ? vtt : manifest.tracks.toList();
      if (tracks.isEmpty) return const [];
      ClosedCaptionTrackInfo? match;
      final wanted = language.toLowerCase();
      for (final track in tracks) {
        if (track.language.code.toLowerCase().startsWith(wanted)) {
          match = track;
          break;
        }
      }
      match ??= tracks.first;
      final track = await _yt.videos.closedCaptions.get(match);
      return [
        for (final cue in track.captions)
          if (cue.text.trim().isNotEmpty)
            CaptionCue(start: cue.offset, end: cue.end, text: cue.text.trim()),
      ];
    } catch (error) {
      debugPrint('Captions unavailable: $error');
      return const [];
    }
  }

  Future<List<CommentModel>> comments(String videoId) async {
    try {
      final video = await _yt.videos.get(videoId);
      // ignore: deprecated_member_use
      final page = await _yt.videos.commentsClient.getComments(video);
      if (page == null) return const [];
      return _mapComments(page.take(40));
    } catch (error) {
      debugPrint('Comment fallback unavailable: $error');
      return const [];
    }
  }

  Future<List<VideoModel>> relatedTo(String videoId) async {
    try {
      final video = await _yt.videos.get(videoId);
      final related = await _yt.videos.getRelatedVideos(video);
      if (related == null) return const [];
      return related.take(12).map(mapVideo).toList();
    } catch (error) {
      debugPrint('Related videos unavailable: $error');
      return const [];
    }
  }

  T? _pickShort<T>(
    List<T> items,
    VideoResolution Function(T item) resolution,
    int Function(T a, T b) compareBitrate, {
    int target = 720,
  }) {
    if (items.isEmpty) return null;
    final sorted = [...items]
      ..sort((a, b) {
        final rank = _shortRank(
          resolution(a),
          target,
        ).compareTo(_shortRank(resolution(b), target));
        if (rank != 0) {
          return rank;
        }
        return compareBitrate(a, b);
      });
    return sorted.first;
  }

  int _shortRank(VideoResolution resolution, int target) {
    final vertical = resolution.height >= resolution.width ? 0 : 1;
    final longSide = resolution.height > resolution.width
        ? resolution.height
        : resolution.width;
    return vertical * 100000 + (longSide - target).abs();
  }

  List<QualityOption> _qualities(StreamManifest manifest) {
    final chosen = <int, QualityOption>{};
    void consider(int height, Uri url, bool audio, String container) {
      if (height <= 0) {
        return;
      }
      final current = chosen[height];
      if (current == null || (audio && !current.includesAudio)) {
        chosen[height] = QualityOption(
          label: '${height}p',
          url: url,
          includesAudio: audio,
          height: height,
          fileExtension: container,
        );
      }
    }

    final muxed = [...manifest.muxed]
      ..sort((a, b) => b.bitrate.compareTo(a.bitrate));
    for (final item in muxed) {
      consider(
        item.videoResolution.height,
        item.url,
        true,
        _extensionOf(item.container.name),
      );
    }
    final videoOnly = [...manifest.videoOnly]
      ..sort((a, b) => b.bitrate.compareTo(a.bitrate));
    for (final item in videoOnly) {
      consider(
        item.videoResolution.height,
        item.url,
        false,
        _extensionOf(item.container.name),
      );
    }
    final hls = [...manifest.hls.whereType<HlsMuxedStreamInfo>()]
      ..sort((a, b) => b.bitrate.compareTo(a.bitrate));
    for (final item in hls) {
      consider(item.videoResolution.height, item.url, true, 'mp4');
    }
    final qualities = chosen.values.toList()
      ..sort((a, b) => b.height.compareTo(a.height));
    return qualities;
  }

  List<QualityOption> _downloadQualities(StreamManifest manifest) {
    final seen = <String>{};
    final options = <QualityOption>[];
    void add({
      required int height,
      required Uri url,
      required bool streamHasAudio,
      required String container,
      required String codec,
      required String size,
    }) {
      if (height <= 0) return;
      final type = container.toUpperCase();
      final key = '$height|$type|${_codecLabel(codec)}';
      if (!seen.add(key)) return;
      final pretty = _knownSize(size);
      options.add(
        QualityOption(
          label: '${height}p $type',
          url: url,
          includesAudio: streamHasAudio,
          height: height,
          fileExtension: container,
          detail: pretty.isEmpty ? 'with audio' : '$pretty · with audio',
        ),
      );
    }

    for (final item in manifest.muxed.where((item) => _hosted(item.url))) {
      add(
        height: item.videoResolution.height,
        url: item.url,
        streamHasAudio: true,
        container: _extensionOf(item.container.name),
        codec: item.videoCodec,
        size: item.size.toString(),
      );
    }
    for (final item in manifest.videoOnly.where((item) => _hosted(item.url))) {
      add(
        height: item.videoResolution.height,
        url: item.url,
        streamHasAudio: false,
        container: _extensionOf(item.container.name),
        codec: item.videoCodec,
        size: item.size.toString(),
      );
    }
    for (final item in manifest.hls.whereType<HlsMuxedStreamInfo>().where(
      (item) => _hosted(item.url),
    )) {
      add(
        height: item.videoResolution.height,
        url: item.url,
        streamHasAudio: true,
        container: 'mp4',
        codec: item.videoCodec,
        size: item.size.toString(),
      );
    }
    options.sort((a, b) {
      final byHeight = b.height.compareTo(a.height);
      if (byHeight != 0) return byHeight;
      return a.label.compareTo(b.label);
    });
    return options;
  }

  List<QualityOption> _audioQualities(
    StreamManifest manifest,
    Duration? duration,
  ) {
    final seen = <String>{};
    final options = <QualityOption>[];
    final mp3Sources = <AudioOnlyStreamInfo>[];
    for (final item in manifest.audioOnly.where((item) => _hosted(item.url))) {
      final ext = _extensionOf(item.container.name);
      final type = _audioType(ext);
      final kbps = _snapKbps(item.bitrate.bitsPerSecond);
      if (kbps <= 0 || !seen.add('$kbps|$type')) continue;
      options.add(
        QualityOption(
          label: '$kbps kbps $type',
          url: item.url,
          includesAudio: true,
          fileExtension: ext,
          detail: _knownSize(item.size.toString()),
          audioOnly: true,
          bitrateKbps: kbps,
        ),
      );
      if (ext == 'm4a' || ext == 'mp4') mp3Sources.add(item);
    }
    for (final item in mp3Sources) {
      final kbps = _snapKbps(item.bitrate.bitsPerSecond);
      if (kbps <= 0 || !seen.add('$kbps|MP3')) continue;
      options.add(
        QualityOption(
          label: '$kbps kbps MP3',
          url: item.url,
          includesAudio: true,
          fileExtension: _extensionOf(item.container.name),
          detail: _estimateAudioSize(kbps, duration),
          audioOnly: true,
          transcodeMp3: true,
          bitrateKbps: kbps,
        ),
      );
    }
    options.sort((a, b) {
      final byRate = b.bitrateKbps.compareTo(a.bitrateKbps);
      if (byRate != 0) return byRate;
      return a.label.compareTo(b.label);
    });
    return options;
  }

  String _knownSize(String size) {
    if (size.isEmpty || size.startsWith('0.00')) return '';
    return size;
  }

  String _estimateAudioSize(int kbps, Duration? duration) {
    if (duration == null || duration.inSeconds <= 0 || kbps <= 0) return '';
    final bytes = kbps * 1000 / 8 * duration.inSeconds;
    if (bytes >= 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }
    if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(2)} KB';
    return '${bytes.round()} B';
  }

  int _snapKbps(int bitsPerSecond) {
    if (bitsPerSecond <= 0) return 0;
    final raw = (bitsPerSecond / 1000).round();
    const steps = [48, 64, 96, 128, 160, 192, 256, 320];
    var best = raw;
    var distance = 99;
    for (final step in steps) {
      final gap = (raw - step).abs();
      if (gap <= 8 && gap < distance) {
        distance = gap;
        best = step;
      }
    }
    return best;
  }

  String _audioType(String extension) {
    switch (extension) {
      case 'm4a':
      case 'mp4':
        return 'M4A';
      case 'mp3':
        return 'MP3';
      case 'webm':
        return 'WEBM';
      case 'ogg':
        return 'OGG';
      default:
        return extension.toUpperCase();
    }
  }

  Future<void> _ensureVisitor() {
    final pending = _visitorLoad;
    if (pending != null) return pending;
    final load = _loadVisitor();
    _visitorLoad = load;
    return load;
  }

  Future<void> _loadVisitor() async {
    try {
      final response = await http
          .get(
            Uri.parse('https://www.youtube.com/'),
            headers: {
              'User-Agent':
                  'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
              'Accept-Language': 'en',
            },
          )
          .timeout(const Duration(seconds: 12));
      final visitor = RegExp(
        r'"VISITOR_DATA":"([^"]+)"',
      ).firstMatch(response.body)?.group(1);
      if (visitor == null || visitor.isEmpty) {
        _visitorLoad = null;
        return;
      }
      _visitorData = visitor;
    } catch (error) {
      _visitorLoad = null;
      debugPrint('Visitor data skipped: $error');
    }
  }

  Future<StreamManifest> _loadManifest(String videoId) async {
    await _ensureVisitor();
    final previous = _http.attachSession;
    _http.attachSession = false;
    StreamManifest? manifest;
    try {
      manifest = await _raceManifest(videoId);
    } finally {
      _http.attachSession = previous;
    }
    if (manifest != null) return manifest;
    _applySession();
    manifest = await _raceManifest(videoId);
    if (manifest != null) return manifest;
    throw StateError('This video cannot be played right now.');
  }

  Future<StreamManifest?> _raceManifest(String videoId) async {
    final first = await Future.wait([
      _manifest(videoId, _clientWithVisitor(_producer), watchPage: false),
      _manifest(
        videoId,
        _clientWithVisitor(YoutubeApiClient.ios),
        watchPage: false,
      ),
      _manifest(
        videoId,
        _clientWithVisitor(YoutubeApiClient.androidSdkless),
        watchPage: false,
      ),
    ]);
    if (first[0] != null) return first[0];
    if (first[1] != null) return first[1];
    if (first[2] != null) return first[2];
    final later = await Future.wait([
      _manifest(
        videoId,
        _clientWithVisitor(YoutubeApiClient.tv),
        watchPage: true,
      ),
      _manifest(
        videoId,
        _clientWithVisitor(YoutubeApiClient.androidVr),
        watchPage: false,
      ),
    ]);
    if (later[0] != null) return later[0];
    if (later[1] != null) return later[1];
    return null;
  }

  Future<({Uri url, bool includesAudio})> _choosePlayable({
    required List<Uri> withAudio,
    required List<Uri> videoOnly,
    Uri? audio,
  }) async {
    final client = http.Client();
    try {
      for (final url in withAudio) {
        if (await _answers(client, url)) {
          return (url: url, includesAudio: true);
        }
      }
      for (final url in videoOnly) {
        if (await _answers(client, url)) {
          return (url: url, includesAudio: false);
        }
      }
      if (audio != null && await _answers(client, audio)) {
        return (url: audio, includesAudio: true);
      }
    } finally {
      client.close();
    }
    throw StateError('This video cannot be played right now.');
  }

  Future<bool> _answers(http.Client client, Uri url) async {
    if (!_hosted(url)) return false;
    try {
      final request = http.Request('GET', url)
        ..headers['User-Agent'] =
            'com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip'
        ..headers['Range'] = 'bytes=0-1';
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 8));
      final ok = response.statusCode == 200 || response.statusCode == 206;
      await response.stream.drain<void>();
      return ok;
    } catch (error) {
      debugPrint('Stream probe skipped: $error');
      return false;
    }
  }

  List<Uri> _urlsByHeight(
    List<VideoOnlyStreamInfo> items,
    int maxHeight,
  ) {
    if (items.isEmpty) return const [];
    final sorted = [...items]
      ..sort(
        (a, b) => b.videoResolution.height.compareTo(a.videoResolution.height),
      );
    final under = [
      for (final item in sorted)
        if (item.videoResolution.height <= maxHeight) item.url,
    ];
    final source = under.isNotEmpty
        ? under
        : [for (final item in sorted) item.url];
    return source.take(4).toList();
  }

  String _extensionFromUrl(Uri url) {
    final mime = url.queryParameters['mime'] ?? '';
    if (mime.contains('webm')) return 'webm';
    if (mime.contains('3gpp')) return '3gp';
    return 'mp4';
  }

  YoutubeApiClient _clientWithVisitor(YoutubeApiClient source) {
    final visitor = _visitorData;
    if (visitor == null || visitor.isEmpty) return source;
    final payload = _cloneMap(source.payload);
    final context = payload['context'];
    if (context is Map<String, dynamic>) {
      final client = context['client'];
      if (client is Map<String, dynamic>) client['visitorData'] = visitor;
    }
    return YoutubeApiClient(payload, source.apiUrl, headers: source.headers);
  }

  Map<String, dynamic> _cloneMap(Map source) {
    return {
      for (final entry in source.entries)
        entry.key.toString(): entry.value is Map
            ? _cloneMap(entry.value as Map)
            : entry.value is List
            ? [...entry.value as List]
            : entry.value,
    };
  }

  Future<StreamManifest?> _manifest(
    String videoId,
    YoutubeApiClient client, {
    required bool watchPage,
  }) async {
    try {
      final manifest = await _yt.videos.streamsClient.getManifest(
        videoId,
        ytClients: [client],
        requireWatchPage: watchPage,
      );
      if (_manifestHasHost(manifest)) return manifest;
    } catch (error) {
      debugPrint('Stream lookup skipped: $error');
    }
    return null;
  }

  bool _manifestHasHost(StreamManifest manifest) {
    if (manifest.muxed.any((item) => _hosted(item.url))) return true;
    if (manifest.videoOnly.any((item) => _hosted(item.url))) return true;
    if (manifest.audioOnly.any((item) => _hosted(item.url))) return true;
    return manifest.hls.any((item) => _hosted(item.url));
  }

  bool _hosted(Uri url) {
    if (url.host.isEmpty) return false;
    return url.scheme == 'https' || url.scheme == 'http';
  }

  String _codecLabel(String codec) {
    final value = codec.toLowerCase();
    if (value.contains('avc') || value.contains('h264')) return 'H.264';
    if (value.contains('vp9')) return 'VP9';
    if (value.contains('av01') || value.contains('av1')) return 'AV1';
    if (value.contains('vp8')) return 'VP8';
    if (value.isEmpty) return '';
    final head = value.split('.').first;
    return head.toUpperCase();
  }

  Future<int?> _dislikeCount(String videoId) async {
    try {
      final uri = Uri.parse(
        'https://returnyoutubedislikeapi.com/votes?videoId=$videoId',
      );
      final response = await http.get(uri).timeout(const Duration(seconds: 8));
      if (response.statusCode >= 400) return null;
      final decoded = jsonDecode(response.body);
      if (decoded is! Map) return null;
      final value = decoded['dislikes'];
      if (value is num) return value.toInt();
      return null;
    } catch (error) {
      debugPrint('Dislike count unavailable: $error');
      return null;
    }
  }

  List<CommentModel> _mapComments(Iterable<Comment> comments) {
    return [
      for (final comment in comments)
        CommentModel(
          author: comment.author,
          channelId: comment.channelId.value,
          text: comment.text,
          likeCount: comment.likeCount,
          publishedTime: comment.publishedTime,
          replyCount: comment.replyCount,
          hearted: comment.isHearted,
        ),
    ];
  }

  List<T> _h264<T>(List<T> items, String Function(T item) codec) {
    final avc = [
      for (final item in items)
        if (codec(item).toLowerCase().contains('avc')) item,
    ];
    if (avc.isNotEmpty) return avc;
    final playable = [
      for (final item in items)
        if (!codec(item).toLowerCase().contains('av01')) item,
    ];
    return playable.isNotEmpty ? playable : items;
  }

  T? _bestHeight<T>(List<T> items, int Function(T item) height, int maxHeight) {
    if (items.isEmpty) return null;
    final sorted = [...items]..sort((a, b) => height(b).compareTo(height(a)));
    for (final item in sorted) {
      if (height(item) <= maxHeight) return item;
    }
    return sorted.last;
  }

  AudioOnlyStreamInfo? _bestAudio(List<AudioOnlyStreamInfo> items) {
    if (items.isEmpty) return null;
    final sorted = [...items]..sort((a, b) => b.bitrate.compareTo(a.bitrate));
    return sorted.first;
  }

  AudioOnlyStreamInfo? _portableAudio(List<AudioOnlyStreamInfo> items) {
    final portable = [
      for (final item in items)
        if (_isPortableAudio(item.container.name)) item,
    ];
    return _bestAudio(portable);
  }

  bool _isPortableAudio(String container) {
    final name = container.toLowerCase();
    return name.contains('m4a') || name.contains('mp3') || name.contains('mp4');
  }

  String _extensionOf(String container) {
    final name = container.toLowerCase();
    if (name.contains('webm')) return 'webm';
    if (name.contains('m4a')) return 'm4a';
    if (name.contains('mp4') || name.contains('mpeg')) return 'mp4';
    if (name.contains('3g')) return '3gp';
    return name.isEmpty ? 'mp4' : name;
  }
}

class CommentFeed {
  const CommentFeed(this.comments, [this._page]);

  final List<CommentModel> comments;
  final CommentsList? _page;

  bool get hasMore => _page != null;

  Future<CommentFeed> next() async {
    final page = _page;
    if (page == null) return const CommentFeed([]);
    final following = await page.nextPage();
    if (following == null || following.isEmpty) return const CommentFeed([]);
    return CommentFeed([
      for (final comment in following)
        CommentModel(
          author: comment.author,
          channelId: comment.channelId.value,
          text: comment.text,
          likeCount: comment.likeCount,
          publishedTime: comment.publishedTime,
          replyCount: comment.replyCount,
          hearted: comment.isHearted,
        ),
    ], following);
  }
}
