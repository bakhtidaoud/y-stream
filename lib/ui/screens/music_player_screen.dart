import 'package:material_ui/material_ui.dart';

import '../../core/app_nav.dart';
import '../../core/app_scope.dart';
import '../../core/constants.dart';
import '../../core/l10n.dart';
import '../../core/getx.dart';
import '../../services/innertube_api_service.dart';
import '../../services/media_session_controller.dart';
import '../playback.dart';
import '../widgets/download_sheet.dart';
import '../widgets/video_card.dart';
import 'auth_webview_screen.dart';

class MusicPlayerScreen extends StatefulWidget {
  const MusicPlayerScreen({super.key});

  @override
  State<MusicPlayerScreen> createState() => _MusicPlayerScreenState();
}

class _MusicPlayerScreenState extends State<MusicPlayerScreen> {
  VideoRating _rating = VideoRating.none;
  var _busy = false;
  String? _trackedId;
  MediaSessionController? _session;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final media = YStreamScope.of(context).media;
    if (identical(_session, media)) return;
    _session = media;
    media.attachSurface();
  }

  @override
  void dispose() {
    _session?.detachSurface();
    super.dispose();
  }

  Future<void> _like(MediaSessionController media) async {
    if (_busy) return;
    final services = YStreamScope.of(context);
    final video = media.current?.video;
    if (video == null || !_rateable(video.id)) return;
    if (!services.auth.isSignedIn) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('signInLike')),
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
    final next = _rating == VideoRating.liked
        ? VideoRating.none
        : VideoRating.liked;
    setState(() {
      _busy = true;
      _rating = next;
    });
    try {
      await services.innertube.rateVideo(video.id, next);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _rating = next == VideoRating.liked
            ? VideoRating.none
            : VideoRating.liked;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(AppFormat.friendlyError(error))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _download(MediaSessionController media) async {
    final playback = media.current;
    if (playback == null) return;
    if (media.playingLocalFile) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('audioAlreadySaved'))),
      );
      return;
    }
    try {
      final started = await showVideoDownloadSheet(
        context,
        playback,
        audioOnly: true,
      );
      if (!started || !mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(
        SnackBar(content: Text(context.tr('audioDownloadStarted'))),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(AppFormat.friendlyError(error))));
    }
  }

  Future<void> _watchVideo(MediaSessionController media) async {
    if (!media.hasVideoSource) return;
    await media.setPresentation(audioOnly: false);
    if (!mounted) return;
    AppNav.replacePlayback(playbackPage(false));
  }

  Future<void> _speed(MediaSessionController media) async {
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

  Future<void> _sleep(MediaSessionController media) async {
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
              title: Text(context.tr('endOfTrack')),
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

  @override
  Widget build(BuildContext context) {
    final media = YStreamScope.of(context).media;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        leading: IconButton(
          tooltip: context.tr('minimize'),
          onPressed: AppNav.back,
          icon: const Icon(Icons.keyboard_arrow_down_rounded),
        ),
        title: Text(
          context.tr('listening'),
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 14),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: context.tr('queue'),
            onPressed: () => _showQueue(media),
            icon: const Icon(Icons.queue_music_rounded),
          ),
        ],
      ),
      body: GetBuilder<MediaSessionController>(
        builder: (media) {
          final video = media.current?.video;
          if (video == null) {
            return Center(child: Text(context.tr('nothingPlaying')));
          }
          if (video.id != _trackedId) {
            _trackedId = video.id;
            _rating = VideoRating.none;
          }
          final glow = _ambient(video.id.isEmpty ? video.title : video.id);
          final sleep = media.sleepAtEnd
              ? context.tr('endOfTrack')
              : (media.sleepLabel ?? context.tr('sleep'));
          return Padding(
            padding: const EdgeInsets.fromLTRB(28, 8, 28, 20),
            child: Column(
              children: [
                Expanded(
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(28),
                          boxShadow: [
                            BoxShadow(
                              color: glow.withValues(alpha: 0.42),
                              blurRadius: 56,
                              spreadRadius: 6,
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(28),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              border: Border.all(color: AppColors.border),
                            ),
                            child: YStreamImage(url: video.thumbnailUrl),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                Text(
                  video.title,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 6),
                Text(
                  video.author,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppColors.cyan),
                ),
                if (media.queue.length > 1) ...[
                  const SizedBox(height: 4),
                  Text(
                    '${media.queueIndex + 1} of ${media.queue.length}',
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 12,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      tooltip: _rating == VideoRating.liked
                          ? context.tr('unlike')
                          : context.tr('like'),
                      onPressed: _busy ? null : () => _like(media),
                      icon: Icon(
                        _rating == VideoRating.liked
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                      ),
                      color: _rating == VideoRating.liked
                          ? AppColors.crimson
                          : AppColors.textSecondary,
                    ),
                    IconButton(
                      tooltip: context.tr('downloadAudioTip'),
                      onPressed: () => _download(media),
                      icon: const Icon(Icons.download_rounded),
                      color: AppColors.textSecondary,
                    ),
                  ],
                ),
                _seek(media),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      tooltip: context.tr('previous'),
                      iconSize: 36,
                      onPressed: media.skipPrevious,
                      icon: const Icon(Icons.skip_previous_rounded),
                    ),
                    StreamBuilder<bool>(
                      stream: media.player.stream.playing,
                      initialData: media.player.state.playing,
                      builder: (context, snapshot) {
                        final playing = snapshot.data ?? false;
                        return IconButton(
                          tooltip: playing
                              ? context.tr('pause')
                              : context.tr('play'),
                          iconSize: 72,
                          onPressed: media.toggle,
                          icon: Icon(
                            playing
                                ? Icons.pause_circle_filled_rounded
                                : Icons.play_circle_fill_rounded,
                          ),
                          color: AppColors.crimson,
                        );
                      },
                    ),
                    IconButton(
                      tooltip: context.tr('next'),
                      iconSize: 36,
                      onPressed: media.skipNext,
                      icon: const Icon(Icons.skip_next_rounded),
                    ),
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    IconButton(
                      tooltip: media.shuffle
                          ? context.tr('shuffleOn')
                          : context.tr('shuffle'),
                      onPressed: media.toggleShuffle,
                      icon: const Icon(Icons.shuffle_rounded),
                      color: media.shuffle
                          ? AppColors.cyan
                          : AppColors.textSecondary,
                    ),
                    IconButton(
                      tooltip: _repeatTip(media.repeatMode),
                      onPressed: media.cycleRepeat,
                      icon: Icon(
                        media.repeatMode == PlaybackRepeat.one
                            ? Icons.repeat_one_rounded
                            : Icons.repeat_rounded,
                      ),
                      color: media.repeatMode == PlaybackRepeat.off
                          ? AppColors.textSecondary
                          : AppColors.cyan,
                    ),
                    TextButton(
                      onPressed: () => _speed(media),
                      child: Text('${media.playbackRate}x'),
                    ),
                    TextButton(
                      onPressed: () => _sleep(media),
                      child: Text(sleep),
                    ),
                  ],
                ),
                if (media.hasVideoSource)
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () => _watchVideo(media),
                      icon: const Icon(Icons.videocam_rounded),
                      label: Text(context.tr('watchVideo')),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _seek(MediaSessionController media) {
    return StreamBuilder<Duration>(
      stream: media.player.stream.position,
      initialData: media.player.state.position,
      builder: (context, snapshot) {
        final duration = media.player.state.duration;
        final max = duration.inMilliseconds <= 0
            ? 1.0
            : duration.inMilliseconds.toDouble();
        final position = snapshot.data ?? Duration.zero;
        final value = position.inMilliseconds.clamp(0, max.toInt()).toDouble();
        final remaining = duration - position;
        final left = remaining < Duration.zero ? Duration.zero : remaining;
        return Column(
          children: [
            Slider(
              min: 0,
              max: max,
              value: value,
              onChanged: (next) =>
                  media.seek(Duration(milliseconds: next.round())),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  AppFormat.clock(position),
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
                Text(
                  '-${AppFormat.clock(left)}',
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

  bool _rateable(String id) {
    return id.isNotEmpty &&
        !id.contains('/') &&
        !id.contains('\\') &&
        !id.contains(':');
  }

  Future<void> _showQueue(MediaSessionController media) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surface,
      showDragHandle: true,
      builder: (context) {
        final height = MediaQuery.sizeOf(context).height * 0.62;
        return SizedBox(
          height: height,
          child: GetBuilder<MediaSessionController>(
            builder: (media) {
              final items = media.queue;
              return Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            context.tr('queue'),
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          '${items.length}',
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: items.isEmpty
                        ? Center(
                            child: Text(
                              context.tr('noQueue'),
                              style: const TextStyle(
                                color: AppColors.textSecondary,
                              ),
                            ),
                          )
                        : ReorderableListView.builder(
                            buildDefaultDragHandles: false,
                            itemCount: items.length,
                            onReorderItem: media.moveQueueItem,
                            proxyDecorator: (child, index, animation) {
                              return Material(
                                color: AppColors.surfaceRaised,
                                elevation: 6,
                                borderRadius: BorderRadius.circular(12),
                                child: child,
                              );
                            },
                            itemBuilder: (context, index) {
                              final item = items[index];
                              final current = index == media.queueIndex;
                              final key = item.localPath.isEmpty
                                  ? item.id
                                  : item.localPath;
                              return Dismissible(
                                key: ValueKey(key),
                                direction: DismissDirection.endToStart,
                                onDismissed: (_) => media.removeQueueItem(item),
                                background: Container(
                                  alignment: Alignment.centerRight,
                                  color: AppColors.crimson,
                                  padding: const EdgeInsets.only(right: 20),
                                  child: const Icon(
                                    Icons.delete_rounded,
                                    color: Colors.white,
                                  ),
                                ),
                                child: Material(
                                  color: current
                                      ? AppColors.surfaceRaised
                                      : AppColors.surface,
                                  child: ListTile(
                                    onTap: () => media.playQueueIndex(index),
                                    leading: Icon(
                                      current
                                          ? Icons.equalizer_rounded
                                          : Icons.music_note_rounded,
                                      color: current
                                          ? AppColors.cyan
                                          : AppColors.textMuted,
                                    ),
                                    title: Text(
                                      item.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: current
                                            ? AppColors.cyan
                                            : AppColors.textPrimary,
                                        fontWeight: current
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                      ),
                                    ),
                                    subtitle: Text(
                                      item.author,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    trailing: ReorderableDragStartListener(
                                      index: index,
                                      child: const Icon(
                                        Icons.drag_handle_rounded,
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  String _repeatTip(PlaybackRepeat mode) {
    return switch (mode) {
      PlaybackRepeat.off => context.tr('repeat'),
      PlaybackRepeat.all => context.tr('repeatQueue'),
      PlaybackRepeat.one => context.tr('repeatTrack'),
    };
  }
}

Color _ambient(String seed) {
  var hash = 0;
  for (final unit in seed.codeUnits) {
    hash = (hash * 33 + unit) & 0xFFFFFF;
  }
  return HSLColor.fromAHSL(1, (hash % 360).toDouble(), 0.7, 0.56).toColor();
}
