import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/app_nav.dart';
import '../../core/app_scope.dart';
import '../../core/constants.dart';
import '../../core/l10n.dart';
import '../../core/getx.dart';
import '../../models/comment_model.dart';
import '../../models/video_model.dart';
import '../../services/innertube_api_service.dart';
import '../../services/media_session_controller.dart';
import '../../services/settings_service.dart';
import '../../services/stream_extractor_service.dart';
import '../playback.dart';
import '../widgets/download_sheet.dart';
import '../widgets/video_card.dart';
import 'auth_webview_screen.dart';
import 'channel_screen.dart';
import 'search_screen.dart';

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  CommentFeed? _comments;
  List<VideoModel> _related = const [];
  List<_Chapter> _chapters = const [];
  var _showChrome = true;
  var _seeking = false;
  double _seekValue = 0;
  VideoRating _rating = VideoRating.none;
  int? _likes;
  int? _dislikes;
  var _ratingBusy = false;
  double _dim = 0;
  String? _hint;
  Timer? _hintTimer;
  double? _dragOriginY;
  double _dragOriginVolume = 100;
  double _dragOriginDim = 0;
  var _dragLeft = false;
  double? _doubleTapX;
  Duration? _skippedUntil;
  MediaSessionController? _session;
  String? _trackedId;
  var _fullscreen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _loadExtras();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final media = YStreamScope.of(context).media;
    if (identical(_session, media)) return;
    _session?.removeListener(_onSession);
    _session = media;
    _trackedId = media.current?.video.id;
    media.addListener(_onSession);
    media.attachSurface();
  }

  @override
  void dispose() {
    _hintTimer?.cancel();
    _session?.removeListener(_onSession);
    _session?.detachSurface();
    if (_fullscreen) {
      unawaited(_restoreChrome());
    }
    super.dispose();
  }

  Future<void> _restoreChrome() async {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    await SystemChrome.setPreferredOrientations(DeviceOrientation.values);
  }

  Future<void> _toggleFullscreen() async {
    final next = !_fullscreen;
    setState(() => _fullscreen = next);
    if (next) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      return;
    }
    await _restoreChrome();
  }

  Future<void> _enterMiniWindow() async {
    try {
      await const MethodChannel(
        'com.ystream/session',
      ).invokeMethod<bool>('enterPip');
    } catch (error) {
      debugPrint('Picture in picture skipped: $error');
    }
  }

  void _onSession() {
    if (!mounted) return;
    final id = _session?.current?.video.id;
    if (id == null || id == _trackedId) return;
    _trackedId = id;
    setState(() {
      _rating = VideoRating.none;
      _comments = null;
      _related = const [];
      _chapters = const [];
      _likes = _session?.current?.video.likeCount;
      _dislikes = _session?.current?.video.dislikeCount;
    });
    unawaited(_loadExtras());
  }

  Future<void> _loadExtras() async {
    final services = YStreamScope.of(context);
    final video = services.media.current?.video;
    if (video == null) return;
    _likes = video.likeCount;
    _dislikes = video.dislikeCount;
    CommentFeed comments = const CommentFeed([]);
    try {
      final live = await services.innertube.comments(video.id);
      comments = live.isEmpty
          ? await services.streams.commentPage(video.id)
          : CommentFeed(live);
    } catch (error) {
      debugPrint('Comments skipped: $error');
      try {
        comments = await services.streams.commentPage(video.id);
      } catch (fallback) {
        debugPrint('Comment fallback skipped: $fallback');
      }
    }
    var related = const <VideoModel>[];
    try {
      related = await services.streams.relatedTo(video.id);
    } catch (error) {
      debugPrint('Related videos skipped: $error');
    }
    if (!mounted) return;
    if (YStreamScope.of(context).media.current?.video.id != video.id) {
      return;
    }
    setState(() {
      _comments = comments;
      _related = related;
      _chapters = _parseChapters(video.description);
    });
  }

  void _flash(String text) {
    _hintTimer?.cancel();
    setState(() => _hint = text);
    _hintTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _hint = null);
    });
  }

  Future<void> _seekBy(int seconds) async {
    final media = YStreamScope.of(context).media;
    final current = media.player.state.position;
    final duration = media.player.state.duration;
    var next = current + Duration(seconds: seconds);
    if (next < Duration.zero) next = Duration.zero;
    if (duration > Duration.zero && next > duration) next = duration;
    await media.seek(next);
    if (!mounted) return;
    _flash(seconds < 0 ? '${seconds.abs()}s' : '+${seconds}s');
  }

  Future<void> _toggleAudio() async {
    final media = YStreamScope.of(context).media;
    if (media.current == null) return;
    final nextAudio = !media.audioOnly;
    await media.setPresentation(audioOnly: nextAudio);
    if (!mounted) return;
    AppNav.replacePlayback(playbackPage(nextAudio));
  }

  Future<void> _quality() async {
    final media = YStreamScope.of(context).media;
    final options = media.current?.qualities ?? const <QualityOption>[];
    if (options.isEmpty || !mounted) return;
    final selected = await showModalBottomSheet<QualityOption>(
      context: context,
      backgroundColor: AppColors.surface,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(title: Text(context.tr('quality'))),
            for (final option in options)
              ListTile(
                title: Text(option.label),
                subtitle: Text(
                  option.includesAudio
                      ? context.tr('videoAudio')
                      : context.tr('video'),
                ),
                onTap: () => Navigator.pop(context, option),
              ),
          ],
        ),
      ),
    );
    if (selected == null || !mounted) return;
    final position = media.player.state.position;
    await media.playUri(
      selected.url,
      audioOnly: false,
      position: position,
      companionAudio: selected.includesAudio ? null : media.current?.audioUrl,
    );
  }

  Future<void> _captions() async {
    final media = YStreamScope.of(context).media;
    final tracks = media.captionTracks;
    if (!mounted) return;
    final selected = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppColors.surface,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(title: Text(context.tr('subtitles'))),
            const _CaptionStyleControls(),
            ListTile(
              title: Text(context.tr('off')),
              trailing: media.activeCaptionCode == null
                  ? const Icon(Icons.check_rounded, color: AppColors.cyan)
                  : null,
              onTap: () => Navigator.pop(context, ''),
            ),
            if (tracks.isEmpty)
              ListTile(
                title: Text(
                  context.tr('noSubtitleTracks'),
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
              ),
            for (final track in tracks)
              ListTile(
                title: Text(track.name.isEmpty ? track.code : track.name),
                subtitle: Text(track.code),
                trailing: media.activeCaptionCode == track.code
                    ? const Icon(Icons.check_rounded, color: AppColors.cyan)
                    : null,
                onTap: () => Navigator.pop(context, track.code),
              ),
          ],
        ),
      ),
    );
    if (selected == null || !mounted) return;
    await media.setCaptions(selected.isEmpty ? null : selected);
  }

  Future<void> _download() async {
    final services = YStreamScope.of(context);
    final playback = services.media.current;
    if (playback == null) return;
    final audioOnly =
        services.settings.downloadPreference == DownloadPreference.audioOnly;
    try {
      final started = await showVideoDownloadSheet(
        context,
        playback,
        audioOnly: audioOnly,
      );
      if (!started || !mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.tr('downloadStarted'))));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(AppFormat.friendlyError(error))));
    }
  }

  Future<void> _rate(VideoRating next) async {
    if (_ratingBusy) return;
    final services = YStreamScope.of(context);
    final video = services.media.current?.video;
    if (video == null) return;
    if (!services.auth.isSignedIn) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('signInRate')),
          action: SnackBarAction(
            label: context.tr('signIn'),
            onPressed: () {
              AppNav.to(const AuthWebViewScreen());
            },
          ),
        ),
      );
      return;
    }
    final previous = _rating;
    final target = _rating == next ? VideoRating.none : next;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _ratingBusy = true;
      _applyRating(previous, target, video);
    });
    try {
      await services.innertube.rateVideo(video.id, target);
    } catch (error) {
      if (!mounted) return;
      setState(() => _applyRating(target, previous, video));
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(AppFormat.friendlyError(error))));
    } finally {
      if (mounted) setState(() => _ratingBusy = false);
    }
  }

  void _applyRating(VideoRating from, VideoRating to, VideoModel video) {
    var likes = _likes ?? video.likeCount ?? 0;
    var dislikes = _dislikes ?? video.dislikeCount ?? 0;
    if (from == VideoRating.liked) likes = likes > 0 ? likes - 1 : 0;
    if (from == VideoRating.disliked) {
      dislikes = dislikes > 0 ? dislikes - 1 : 0;
    }
    if (to == VideoRating.liked) likes += 1;
    if (to == VideoRating.disliked) dislikes += 1;
    _rating = to;
    _likes = likes;
    _dislikes = dislikes;
  }

  Future<void> _openRelated(VideoModel item) async {
    try {
      await YStreamScope.of(context).media.openItem(item);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(AppFormat.friendlyError(error))));
    }
  }

  void _openDescription(VideoModel video) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      showDragHandle: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.55,
        minChildSize: 0.32,
        maxChildSize: 0.92,
        builder: (context, scroll) => _DescriptionSheet(
          video: video,
          scroll: scroll,
          onSeek: (position) async {
            AppNav.back();
            await YStreamScope.of(this.context).media.seek(position);
          },
        ),
      ),
    );
  }

  void _openComments(String videoId) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      showDragHandle: true,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.62,
        minChildSize: 0.35,
        maxChildSize: 0.92,
        builder: (context, scroll) => _CommentsSheet(
          videoId: videoId,
          initial: _comments,
          scroll: scroll,
        ),
      ),
    );
  }

  void _openChannel(VideoModel video) {
    if (video.channelId.isEmpty) return;
    AppNav.to(
      ChannelScreen(channelId: video.channelId, title: video.author),
    );
  }

  @override
  Widget build(BuildContext context) {
    final services = YStreamScope.of(context);
    return GetBuilder<MediaSessionController>(
      builder: (media) {
        final playback = media.current;
        final video = playback?.video;
        if (video == null) {
          return Scaffold(
            body: Center(child: Text(context.tr('nothingPlaying'))),
          );
        }
        if (_fullscreen || media.pictureInPicture) {
          return Scaffold(
            backgroundColor: Colors.black,
            body: LayoutBuilder(
              builder: (context, constraints) => _surface(
                media,
                services.settings.backgroundAudio,
                constraints.maxWidth,
                constraints.maxHeight,
              ),
            ),
          );
        }
        return Scaffold(
          backgroundColor: AppColors.background,
          body: Column(
            children: [
              SafeArea(
                bottom: false,
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: LayoutBuilder(
                    builder: (context, constraints) => _surface(
                      media,
                      services.settings.backgroundAudio,
                      constraints.maxWidth,
                      constraints.maxHeight,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
                  children: [
                    InkWell(
                      onTap: () => _openDescription(video),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            video.title,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _metaLine(video),
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    InkWell(
                      onTap: () => _openChannel(video),
                      child: Text(
                        video.author,
                        style: const TextStyle(
                          color: AppColors.cyan,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _ratings(video),
                    const SizedBox(height: 8),
                    _transport(media),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _action(
                          Icons.tune_rounded,
                          context.tr('quality'),
                          _quality,
                        ),
                        _action(
                          media.audioOnly
                              ? Icons.videocam_rounded
                              : Icons.headphones_rounded,
                          media.audioOnly
                              ? context.tr('video')
                              : context.tr('music'),
                          _toggleAudio,
                        ),
                        _action(
                          Icons.closed_caption_rounded,
                          context.tr('subtitles'),
                          _captions,
                        ),
                        _action(
                          Icons.download_rounded,
                          context.tr('download'),
                          _download,
                        ),
                        _action(
                          Icons.speed_rounded,
                          '${media.playbackRate}x',
                          _speed,
                        ),
                        _action(
                          Icons.bedtime_rounded,
                          media.sleepLabel == 'End of video'
                              ? context.tr('endOfVideo')
                              : media.sleepLabel ?? context.tr('sleep'),
                          _sleep,
                        ),
                        if (_chapters.isNotEmpty)
                          _action(
                            Icons.bookmark_rounded,
                            context.tr('chapters'),
                            _chaptersSheet,
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _commentPreview(video.id),
                    if (_upcoming(media).isNotEmpty) ...[
                      const SizedBox(height: 22),
                      Text(
                        context.tr('upNext'),
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 8),
                      for (final item in _upcoming(media))
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: SizedBox(
                              width: 96,
                              height: 54,
                              child: YStreamImage(url: item.thumbnailUrl),
                            ),
                          ),
                          title: Text(
                            item.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(item.author),
                          onTap: () => _openRelated(item),
                        ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  ({String label, Duration end})? _skipTarget(Duration position, bool enabled) {
    if (!enabled || _chapters.length < 2) return null;
    for (var index = 0; index < _chapters.length - 1; index++) {
      final chapter = _chapters[index];
      final end = _chapters[index + 1].start;
      if (position < chapter.start || position >= end) continue;
      if (_skippedUntil == end) return null;
      final label = _segmentLabel(chapter.title);
      if (label == null) continue;
      return (label: label, end: end);
    }
    return null;
  }

  String? _segmentLabel(String title) {
    final lower = title.toLowerCase();
    if (lower.contains('sponsor')) return context.tr('skipSponsor');
    if (lower.contains('intro')) return context.tr('skipIntro');
    return null;
  }

  Widget _surface(
    MediaSessionController media,
    bool backgroundAudio,
    double width,
    double height,
  ) {
    return GestureDetector(
      onTap: () => setState(() => _showChrome = !_showChrome),
      onDoubleTapDown: (details) => _doubleTapX = details.localPosition.dx,
      onDoubleTap: () {
        final x = _doubleTapX ?? width / 2;
        unawaited(_seekBy(x < width / 2 ? -10 : 10));
      },
      onVerticalDragStart: (details) {
        _dragLeft = details.localPosition.dx < width / 2;
        _dragOriginY = details.localPosition.dy;
        _dragOriginVolume = media.player.state.volume;
        _dragOriginDim = _dim;
      },
      onVerticalDragUpdate: (details) {
        final origin = _dragOriginY;
        if (origin == null || height <= 0) return;
        final delta = (origin - details.localPosition.dy) / height;
        if (_dragLeft) {
          setState(() => _dim = (_dragOriginDim - delta).clamp(0.0, 0.82));
          _flash(
            context.tr('brightness', {
              'value': '${((1 - _dim) * 100).round()}',
            }),
          );
        } else {
          final volume = (_dragOriginVolume + delta * 100).clamp(0.0, 100.0);
          unawaited(media.setVolume(volume));
          _flash(context.tr('volume', {'value': '${volume.round()}'}));
        }
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Colors.black),
          Offstage(
            offstage: media.audioOnly,
            child: Video(
              controller: media.videoController,
              controls: NoVideoControls,
              pauseUponEnteringBackgroundMode: !backgroundAudio,
              resumeUponEnteringForegroundMode: backgroundAudio,
            ),
          ),
          if (media.audioOnly) _AudioCover(video: media.current!.video),
          if (_dim > 0)
            IgnorePointer(
              child: ColoredBox(color: Colors.black.withValues(alpha: _dim)),
            ),
          if (_showChrome && !media.pictureInPicture) _chrome(),
          StreamBuilder<Duration>(
            stream: media.player.stream.position,
            builder: (context, snapshot) {
              final position = snapshot.data ?? media.player.state.position;
              final settings = YStreamScope.of(context).settings;
              final skip = _skipTarget(position, settings.skipSegmentPrompts);
              final text = media.cueAt(position);
              return Stack(
                children: [
                  if (skip != null)
                    Align(
                      alignment: Alignment.bottomRight,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 12, 48),
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.surface,
                            foregroundColor: AppColors.cyan,
                          ),
                          onPressed: () {
                            _skippedUntil = skip.end;
                            unawaited(media.seek(skip.end));
                          },
                          child: Text(skip.label),
                        ),
                      ),
                    ),
                  if (text != null && text.isNotEmpty)
                    Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: _captionColors(settings.captionContrast).$1,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            child: Text(
                              text,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: _captionColors(settings.captionContrast)
                                    .$2,
                                fontSize: settings.captionFontSize,
                                fontWeight: settings.captionContrast == 2
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          if (_hint != null)
            Center(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xCC0F0F13),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: Text(
                    _hint!,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _chrome() {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xCC0F0F13), Color(0x00000000), Color(0xCC0F0F13)],
        ),
      ),
      child: Column(
        children: [
          Align(
            alignment: Alignment.topLeft,
            child: IconButton(
              onPressed: _fullscreen ? _toggleFullscreen : AppNav.back,
              icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 32),
            ),
          ),
          const Spacer(),
          Align(
            alignment: Alignment.bottomRight,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: context.tr('miniWindow'),
                  onPressed: _enterMiniWindow,
                  icon: const Icon(Icons.picture_in_picture_alt_rounded),
                ),
                IconButton(
                  tooltip: _fullscreen
                      ? context.tr('exitFullscreen')
                      : context.tr('fullscreen'),
                  onPressed: _toggleFullscreen,
                  icon: Icon(
                    _fullscreen
                        ? Icons.fullscreen_exit_rounded
                        : Icons.fullscreen_rounded,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _ratings(VideoModel video) {
    final likes = _likes ?? video.likeCount;
    final dislikes = _dislikes ?? video.dislikeCount;
    return Row(
      children: [
        _rateButton(
          selected: _rating == VideoRating.liked,
          icon: _rating == VideoRating.liked
              ? Icons.thumb_up_rounded
              : Icons.thumb_up_outlined,
          label: likes == null
              ? context.tr('like')
              : AppFormat.compactCount(likes),
          onTap: () => _rate(VideoRating.liked),
        ),
        const SizedBox(width: 8),
        _rateButton(
          selected: _rating == VideoRating.disliked,
          icon: _rating == VideoRating.disliked
              ? Icons.thumb_down_rounded
              : Icons.thumb_down_outlined,
          label: dislikes == null
              ? context.tr('dislike')
              : AppFormat.compactCount(dislikes),
          onTap: () => _rate(VideoRating.disliked),
        ),
      ],
    );
  }

  Widget _rateButton({
    required bool selected,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return ActionChip(
      avatar: Icon(
        icon,
        size: 18,
        color: selected ? Colors.black : AppColors.cyan,
      ),
      label: Text(label),
      onPressed: _ratingBusy ? null : onTap,
      backgroundColor: selected ? Colors.white : AppColors.surface,
      labelStyle: TextStyle(
        color: selected ? Colors.black : AppColors.textPrimary,
        fontWeight: FontWeight.w700,
      ),
      side: const BorderSide(color: AppColors.border),
    );
  }

  Widget _commentPreview(String videoId) {
    final first = _comments == null || _comments!.comments.isEmpty
        ? null
        : _comments!.comments.first;
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _openComments(videoId),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.tr('comments'),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              if (_comments == null)
                Text(
                  context.tr('loadingComments'),
                  style: const TextStyle(color: AppColors.textSecondary),
                )
              else if (first == null)
                Text(
                  context.tr('noComments'),
                  style: const TextStyle(color: AppColors.textSecondary),
                )
              else
                _CommentTile(comment: first),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _speed() async {
    final media = YStreamScope.of(context).media;
    const rates = [0.75, 1.0, 1.25, 1.5, 2.0];
    final selected = await showModalBottomSheet<double>(
      context: context,
      backgroundColor: AppColors.surface,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(title: Text(context.tr('playbackSpeed'))),
            for (final rate in rates)
              ListTile(
                title: Text('${rate}x'),
                trailing: media.playbackRate == rate
                    ? const Icon(Icons.check_rounded, color: AppColors.cyan)
                    : null,
                onTap: () => Navigator.pop(context, rate),
              ),
          ],
        ),
      ),
    );
    if (selected == null || !mounted) return;
    await media.setPlaybackRate(selected);
  }

  Future<void> _sleep() async {
    final media = YStreamScope.of(context).media;
    final selected = await showModalBottomSheet<Duration?>(
      context: context,
      backgroundColor: AppColors.surface,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(title: Text(context.tr('sleepTimer'))),
            ListTile(
              title: Text(context.tr('off')),
              trailing: media.sleepLabel == null
                  ? const Icon(Icons.check_rounded, color: AppColors.cyan)
                  : null,
              onTap: () => Navigator.pop(context, Duration.zero),
            ),
            for (final minutes in [15, 30, 45, 60])
              ListTile(
                title: Text('${minutes}m'),
                onTap: () => Navigator.pop(context, Duration(minutes: minutes)),
              ),
            ListTile(
              title: Text(context.tr('endOfVideo')),
              trailing: media.sleepAtEnd
                  ? const Icon(Icons.check_rounded, color: AppColors.cyan)
                  : null,
              onTap: () => Navigator.pop(context, const Duration(days: 999)),
            ),
          ],
        ),
      ),
    );
    if (selected == null || !mounted) return;
    if (selected == Duration.zero) {
      media.setSleep(null);
    } else if (selected.inDays >= 999) {
      media.setSleep(null, endOfVideo: true);
    } else {
      media.setSleep(selected);
    }
  }

  Future<void> _chaptersSheet() async {
    final chapters = _chapters;
    if (chapters.isEmpty) return;
    final media = YStreamScope.of(context).media;
    final selected = await showModalBottomSheet<Duration>(
      context: context,
      backgroundColor: AppColors.surface,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            ListTile(title: Text(context.tr('chapters'))),
            for (final chapter in chapters)
              ListTile(
                leading: Text(
                  AppFormat.clock(chapter.start),
                  style: const TextStyle(color: AppColors.cyan),
                ),
                title: Text(chapter.title),
                onTap: () => Navigator.pop(context, chapter.start),
              ),
          ],
        ),
      ),
    );
    if (selected == null || !mounted) return;
    await media.seek(selected);
  }

  Widget _transport(MediaSessionController media) {
    return StreamBuilder<Duration>(
      stream: media.player.stream.position,
      initialData: media.player.state.position,
      builder: (context, snapshot) {
        final duration = media.player.state.duration;
        final max = duration.inMilliseconds <= 0
            ? 1.0
            : duration.inMilliseconds.toDouble();
        final position = snapshot.data ?? Duration.zero;
        final value = _seeking
            ? _seekValue
            : position.inMilliseconds.clamp(0, max.toInt()).toDouble();
        final chapter = _chapterAt(position);
        return Column(
          children: [
            if (chapter != null)
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  chapter.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppColors.cyan, fontSize: 12),
                ),
              ),
            if (_chapters.length > 1 && duration > Duration.zero)
              _chapterMarks(duration),
            Slider(
              min: 0,
              max: max,
              value: value.clamp(0, max).toDouble(),
              onChangeStart: (next) => setState(() {
                _seeking = true;
                _seekValue = next;
              }),
              onChanged: (next) => setState(() => _seekValue = next),
              onChangeEnd: (next) async {
                await media.seek(Duration(milliseconds: next.round()));
                if (mounted) setState(() => _seeking = false);
              },
            ),
            Row(
              children: [
                Text(
                  AppFormat.clock(position),
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
                const Spacer(),
                IconButton(
                  onPressed: media.toggle,
                  icon: StreamBuilder<bool>(
                    stream: media.player.stream.playing,
                    initialData: media.player.state.playing,
                    builder: (context, playing) {
                      return Icon(
                        (playing.data ?? false)
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        color: AppColors.crimson,
                        size: 36,
                      );
                    },
                  ),
                ),
                const Spacer(),
                Text(
                  AppFormat.clock(duration),
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  Widget _chapterMarks(Duration duration) {
    final total = duration.inMilliseconds;
    return SizedBox(
      height: 8,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          return Stack(
            children: [
              for (final chapter in _chapters)
                Positioned(
                  left:
                      (chapter.start.inMilliseconds / total).clamp(0, 1) *
                      (width - 2),
                  child: Container(
                    width: 2,
                    height: 8,
                    decoration: BoxDecoration(
                      color: AppColors.cyan.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  _Chapter? _chapterAt(Duration position) {
    _Chapter? current;
    for (final chapter in _chapters) {
      if (chapter.start <= position) current = chapter;
    }
    return current;
  }

  Widget _action(IconData icon, String label, VoidCallback onTap) {
    return ActionChip(
      avatar: Icon(icon, size: 18, color: AppColors.cyan),
      label: Text(label),
      onPressed: onTap,
      backgroundColor: AppColors.surface,
      side: const BorderSide(color: AppColors.border),
    );
  }

  List<VideoModel> _upcoming(MediaSessionController media) {
    final next = media.queueIndex + 1;
    if (media.queue.length > next) {
      return media.queue.sublist(next);
    }
    return _related;
  }

  String _metaLine(VideoModel video) {
    final parts = <String>[
      if (video.viewCount != null && video.viewCount! > 0)
        context.tr('views', {
          'count': AppFormat.compactCount(video.viewCount),
        }),
      if (video.uploadDate != null) _formatDate(video.uploadDate!),
      if (video.uploadDate == null && video.publishedLabel.isNotEmpty)
        video.publishedLabel,
    ];
    return parts.join(' · ');
  }
}

(Color, Color) _captionColors(int contrast) {
  return switch (contrast) {
    0 => (const Color(0x59000000), const Color(0xE6FFFFFF)),
    2 => (const Color(0xFF000000), Colors.white),
    _ => (const Color(0xCC0F0F13), Colors.white),
  };
}

class _CaptionStyleControls extends StatelessWidget {
  const _CaptionStyleControls();

  @override
  Widget build(BuildContext context) {
    return GetBuilder<SettingsService>(
      builder: (settings) {
        final offset = settings.captionOffsetMs / 1000;
        final offsetLabel = offset == 0
            ? '0.0s'
            : '${offset > 0 ? '+' : ''}${offset.toStringAsFixed(1)}s';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(title: Text(context.tr('appearance'))),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final size in [14.0, 18.0, 24.0, 32.0])
                    ChoiceChip(
                      label: Text(
                        size == 14
                            ? 'S'
                            : size == 18
                            ? 'M'
                            : size == 24
                            ? 'L'
                            : 'XL',
                      ),
                      selected: settings.captionFontSize == size,
                      onSelected: (_) => settings.setCaptionFontSize(size),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final item in [0, 1, 2])
                    ChoiceChip(
                      label: Text(
                        item == 0
                            ? context.tr('soft')
                            : item == 1
                            ? context.tr('balanced')
                            : context.tr('high'),
                      ),
                      selected: settings.captionContrast == item,
                      onSelected: (_) => settings.setCaptionContrast(item),
                    ),
                ],
              ),
            ),
            ListTile(
              title: Text(context.tr('syncOffset')),
              subtitle: Text(context.tr('syncOffsetHint')),
              trailing: Text(offsetLabel),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final step in [
                    -2000,
                    -1500,
                    -1000,
                    -500,
                    0,
                    500,
                    1000,
                    1500,
                    2000,
                  ])
                    ChoiceChip(
                      label: Text(_offsetChip(step)),
                      selected: settings.captionOffsetMs == step,
                      onSelected: (_) => settings.setCaptionOffsetMs(step),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

String _offsetChip(int ms) {
  final seconds = ms / 1000;
  if (seconds == 0) return '0';
  final sign = seconds > 0 ? '+' : '';
  return '$sign${seconds.toStringAsFixed(1)}';
}

class _AudioCover extends StatefulWidget {
  const _AudioCover({required this.video});

  final VideoModel video;

  @override
  State<_AudioCover> createState() => _AudioCoverState();
}

class _AudioCoverState extends State<_AudioCover>
    with SingleTickerProviderStateMixin {
  late final AnimationController _bars;

  @override
  void initState() {
    super.initState();
    _bars = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat();
  }

  @override
  void dispose() {
    _bars.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppColors.background,
      child: Row(
        children: [
          const SizedBox(width: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: 92,
              height: 92,
              child: YStreamImage(url: widget.video.thumbnailUrl),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.video.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                AnimatedBuilder(
                  animation: _bars,
                  builder: (context, _) {
                    return Row(
                      children: [
                        for (var i = 0; i < 5; i++)
                          Container(
                            width: 4,
                            height: 8 + 18 * ((i + _bars.value * 5) % 5) / 5,
                            margin: const EdgeInsets.only(right: 4),
                            decoration: BoxDecoration(
                              color: AppColors.cyan,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DescriptionSheet extends StatefulWidget {
  const _DescriptionSheet({
    required this.video,
    required this.scroll,
    required this.onSeek,
  });

  final VideoModel video;
  final ScrollController scroll;
  final ValueChanged<Duration> onSeek;

  @override
  State<_DescriptionSheet> createState() => _DescriptionSheetState();
}

class _DescriptionSheetState extends State<_DescriptionSheet> {
  final List<TapGestureRecognizer> _recognizers = [];
  late final TextSpan _body;

  @override
  void initState() {
    super.initState();
    _body = _description(widget.video.description);
  }

  @override
  void dispose() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final video = widget.video;
    return ListView(
      controller: widget.scroll,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      children: [
        Text(video.title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(
          [
            if (video.viewCount != null)
              context.tr('views', {
                'count': AppFormat.compactCount(video.viewCount),
              }),
            if (video.uploadDate != null) _formatDate(video.uploadDate!),
            video.author,
          ].where((part) => part.isNotEmpty).join(' · '),
          style: const TextStyle(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 16),
        Text.rich(_body),
        if (video.tags.isNotEmpty) ...[
          const SizedBox(height: 18),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final tag in video.tags)
                ActionChip(
                  label: Text('#$tag'),
                  backgroundColor: const Color(0xFF272727),
                  side: BorderSide.none,
                  onPressed: () {
                    AppNav.back();
                    AppNav.to(SearchScreen(initialQuery: tag));
                  },
                ),
            ],
          ),
        ],
      ],
    );
  }

  TextSpan _description(String source) {
    if (source.isEmpty) {
      return TextSpan(
        text: context.tr('noDescription'),
        style: const TextStyle(color: AppColors.textSecondary),
      );
    }
    final pattern = RegExp(r'(https?://[^\s]+)|(\b\d{1,2}:\d{2}(?::\d{2})?\b)');
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final match in pattern.allMatches(source)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: source.substring(cursor, match.start)));
      }
      final token = match.group(0)!;
      final stamp = _clock(token);
      final recognizer = TapGestureRecognizer()
        ..onTap = () {
          if (stamp != null) {
            widget.onSeek(stamp);
            return;
          }
          Clipboard.setData(ClipboardData(text: token));
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(context.tr('linkCopied'))));
        };
      _recognizers.add(recognizer);
      spans.add(
        TextSpan(
          text: token,
          style: const TextStyle(
            color: AppColors.cyan,
            fontWeight: FontWeight.w600,
          ),
          recognizer: recognizer,
        ),
      );
      cursor = match.end;
    }
    if (cursor < source.length) {
      spans.add(TextSpan(text: source.substring(cursor)));
    }
    return TextSpan(
      style: const TextStyle(color: AppColors.textPrimary, height: 1.45),
      children: spans,
    );
  }
}

class _CommentsSheet extends StatefulWidget {
  const _CommentsSheet({
    required this.videoId,
    required this.initial,
    required this.scroll,
  });

  final String videoId;
  final CommentFeed? initial;
  final ScrollController scroll;

  @override
  State<_CommentsSheet> createState() => _CommentsSheetState();
}

class _CommentsSheetState extends State<_CommentsSheet> {
  late List<CommentModel> _items;
  CommentFeed? _feed;
  final _filter = TextEditingController();
  var _keyword = '';
  var _loading = false;
  var _started = false;

  @override
  void initState() {
    super.initState();
    _items = widget.initial?.comments ?? const [];
    _feed = widget.initial;
    widget.scroll.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    widget.scroll.removeListener(_onScroll);
    _filter.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!widget.scroll.hasClients) return;
    final position = widget.scroll.position;
    if (position.pixels < position.maxScrollExtent - 240) return;
    _more();
  }

  Future<void> _load() async {
    if (_started) return;
    _started = true;
    if (_items.isEmpty && mounted) setState(() => _loading = true);
    final services = YStreamScope.of(context);
    var feed = CommentFeed(_items);
    try {
      final live = await services.innertube.comments(widget.videoId);
      if (live.isNotEmpty) feed = CommentFeed(live);
    } catch (error) {
      debugPrint('Comments skipped: $error');
    }
    if (feed.comments.isEmpty) {
      try {
        feed = await services.streams.commentPage(widget.videoId);
      } catch (error) {
        debugPrint('Comment fallback skipped: $error');
      }
    }
    if (!mounted) return;
    setState(() {
      _feed = feed;
      if (feed.comments.isNotEmpty) _items = feed.comments;
      _loading = false;
    });
  }

  Future<void> _more() async {
    final feed = _feed;
    if (_loading || feed == null || !feed.hasMore) return;
    setState(() => _loading = true);
    try {
      final next = await feed.next();
      if (!mounted) return;
      setState(() {
        _items = [..._items, ...next.comments];
        _feed = next.hasMore ? next : null;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final visible = _keyword.isEmpty
        ? _items
        : [
            for (final comment in _items)
              if (comment.text.toLowerCase().contains(_keyword) ||
                  comment.author.toLowerCase().contains(_keyword))
                comment,
          ];
    return ListView(
      controller: widget.scroll,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        Text(
          context.tr('comments'),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _filter,
          onChanged: (value) =>
              setState(() => _keyword = value.trim().toLowerCase()),
          style: const TextStyle(fontSize: 14),
          decoration: InputDecoration(
            isDense: true,
            hintText: context.tr('filterComments'),
            prefixIcon: const Icon(Icons.search_rounded, size: 20),
          ),
        ),
        const SizedBox(height: 12),
        if (_items.isEmpty && _loading)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else if (visible.isEmpty)
          Text(
            _items.isEmpty
                ? context.tr('noComments')
                : context.tr('noCommentsMatch'),
            style: const TextStyle(color: AppColors.textSecondary),
          )
        else
          for (final comment in visible) ...[
            _CommentTile(comment: comment),
            const SizedBox(height: 14),
          ],
        if (_loading && _items.isNotEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          ),
      ],
    );
  }
}

class _CommentTile extends StatelessWidget {
  const _CommentTile({required this.comment});

  final CommentModel comment;

  @override
  Widget build(BuildContext context) {
    final initial = comment.author.trim().isEmpty
        ? '?'
        : comment.author.trim().substring(0, 1).toUpperCase();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 16,
          backgroundColor: const Color(0xFF272727),
          backgroundImage: comment.avatarUrl.isEmpty
              ? null
              : NetworkImage(comment.avatarUrl),
          child: comment.avatarUrl.isEmpty
              ? Text(
                  initial,
                  style: const TextStyle(
                    color: AppColors.cyan,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                )
              : null,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${comment.author}  ·  ${comment.publishedTime}',
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 4),
              Text(comment.text),
              if (comment.likeCount > 0) ...[
                const SizedBox(height: 4),
                Text(
                  context.tr('likesCount', {
                    'count': AppFormat.compactCount(comment.likeCount),
                  }),
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 12,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String _formatDate(DateTime date) {
  return '${_months[date.month - 1]} ${date.day}, ${date.year}';
}

class _Chapter {
  const _Chapter(this.start, this.title);

  final Duration start;
  final String title;
}

List<_Chapter> _parseChapters(String source) {
  if (source.trim().isEmpty) return const [];
  final pattern = RegExp(
    r'(?:^|\n)\s*((?:\d{1,2}:)?\d{1,2}:\d{2})\s*(?:[-–—|:]\s*|\s+)(.+)',
  );
  final chapters = <_Chapter>[];
  for (final match in pattern.allMatches(source)) {
    final start = AppFormat.parseClock(match.group(1));
    var title = match.group(2)?.trim() ?? '';
    final lineBreak = title.indexOf('\n');
    if (lineBreak >= 0) title = title.substring(0, lineBreak).trim();
    if (start == null || title.isEmpty || title.length > 90) continue;
    chapters.add(_Chapter(start, title));
  }
  if (chapters.length < 2) return const [];
  chapters.sort((a, b) => a.start.compareTo(b.start));
  if (chapters.first.start > const Duration(seconds: 1)) return const [];
  return chapters;
}

Duration? _clock(String raw) {
  final parts = raw.split(':');
  if (parts.length < 2 || parts.length > 3) return null;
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
  return Duration(minutes: numbers[0], seconds: numbers[1]);
}
