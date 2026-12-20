import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/app_scope.dart';
import '../../core/constants.dart';
import '../../core/l10n.dart';
import '../../core/getx.dart';
import '../../services/media_session_controller.dart';
import '../playback.dart';
import 'video_card.dart';

/// Keeps the minimized player above every screen, the way YouTube does.
class MiniPlayerOverlay extends StatelessWidget {
  const MiniPlayerOverlay({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final routes = YStreamScope.of(context).miniPlayerRoute;
    return GetBuilder<MediaSessionController>(
      builder: (media) {
        return ValueListenableBuilder<int>(
          valueListenable: routes.depth,
          builder: (context, depth, _) {
            final show =
                routes.covered &&
                media.hasMedia &&
                !media.surfaceExpanded;
            final safe = MediaQuery.paddingOf(context).bottom;
            return Stack(
              children: [
                Padding(
                  padding: EdgeInsets.only(
                    bottom: show ? MiniPlayerBar.height + safe : 0,
                  ),
                  child: child,
                ),
                if (show)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: ColoredBox(
                      color: AppColors.surface,
                      child: SafeArea(
                        top: false,
                        child: const MiniPlayerBar(),
                      ),
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

class MiniPlayerBar extends StatelessWidget {
  const MiniPlayerBar({super.key, this.reserveWhenCovered = false});

  static const height = 66.0;

  final bool reserveWhenCovered;

  @override
  Widget build(BuildContext context) {
    final routes = YStreamScope.of(context).miniPlayerRoute;
    return GetBuilder<MediaSessionController>(
      builder: (media) {
        return ValueListenableBuilder<int>(
          valueListenable: routes.depth,
          builder: (context, depth, _) {
            final current = media.current;
            final hidden = current == null || media.surfaceExpanded;
            if (hidden) {
              return const SizedBox(key: ValueKey('hidden'), height: 0);
            }
            if (reserveWhenCovered && routes.covered) {
              return const SizedBox(
                key: ValueKey('reserved'),
                height: height,
              );
            }
            return _YouTubeMiniPlayer(
              key: ValueKey(current.video.id),
              media: media,
            );
          },
        );
      },
    );
  }
}

class _YouTubeMiniPlayer extends StatelessWidget {
  const _YouTubeMiniPlayer({super.key, required this.media});

  final MediaSessionController media;

  @override
  Widget build(BuildContext context) {
    final current = media.current;
    if (current == null) return const SizedBox.shrink();
    final video = !media.audioOnly && media.hasVideoSource;
    return Dismissible(
      key: ValueKey('mini-${current.video.id}'),
      direction: DismissDirection.down,
      onDismissed: (_) => media.close(),
      child: Material(
        color: AppColors.surface,
        child: InkWell(
          onTap: () => openNowPlaying(context),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Divider(height: 1, thickness: 1, color: AppColors.border),
              SizedBox(
                height: 63,
                child: Row(
                  children: [
                    _Preview(media: media, live: video),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            current.video.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _subtitle(media, current.video.author),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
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
                          onPressed: media.toggle,
                          icon: Icon(
                            playing
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                          ),
                          color: AppColors.textPrimary,
                        );
                      },
                    ),
                    IconButton(
                      tooltip: context.tr('closePlayer'),
                      onPressed: media.close,
                      icon: const Icon(Icons.close_rounded),
                      color: AppColors.textPrimary,
                    ),
                  ],
                ),
              ),
              _progress(media),
            ],
          ),
        ),
      ),
    );
  }

  Widget _progress(MediaSessionController media) {
    final duration = media.player.state.duration;
    return StreamBuilder<Duration>(
      stream: media.player.stream.position,
      initialData: media.player.state.position,
      builder: (context, snapshot) {
        final position = snapshot.data ?? Duration.zero;
        final fraction = duration.inMilliseconds == 0
            ? 0.0
            : (position.inMilliseconds / duration.inMilliseconds)
                  .clamp(0, 1)
                  .toDouble();
        return LinearProgressIndicator(
          value: fraction,
          minHeight: 2,
          backgroundColor: const Color(0x33FFFFFF),
          color: AppColors.crimson,
        );
      },
    );
  }

  String _subtitle(MediaSessionController media, String author) {
    final sleep = media.sleepLabel;
    if (sleep == null || author.isEmpty) return sleep ?? author;
    return '$author · $sleep';
  }
}

class _Preview extends StatefulWidget {
  const _Preview({required this.media, required this.live});

  final MediaSessionController media;
  final bool live;

  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  @override
  void initState() {
    super.initState();
    if (!widget.live) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.media.revealPicture();
    });
  }

  @override
  Widget build(BuildContext context) {
    final media = widget.media;
    final current = media.current;
    if (widget.live) {
      final backgroundAudio = YStreamScope.of(context).settings.backgroundAudio;
      return SizedBox(
        width: 110,
        height: 63,
        child: ColoredBox(
          color: Colors.black,
          child: Video(
            controller: media.videoController,
            controls: NoVideoControls,
            fit: BoxFit.cover,
            pauseUponEnteringBackgroundMode: !backgroundAudio,
            resumeUponEnteringForegroundMode: backgroundAudio,
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 0, 8),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: SizedBox(
          width: 46,
          height: 46,
          child: YStreamImage(url: current?.video.thumbnailUrl ?? ''),
        ),
      ),
    );
  }
}
