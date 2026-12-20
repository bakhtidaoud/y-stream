import 'package:material_ui/material_ui.dart';

import '../../core/app_nav.dart';
import '../../core/app_scope.dart';
import '../../core/constants.dart';
import '../../core/l10n.dart';
import '../../models/video_model.dart';
import '../playback.dart';
import '../screens/auth_webview_screen.dart';
import 'download_sheet.dart';
import '../screens/channel_screen.dart';
import '../screens/main_navigation_scaffold.dart';

class YStreamImage extends StatelessWidget {
  const YStreamImage({super.key, required this.url, this.fit = BoxFit.cover});

  final String url;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) {
      return const ColoredBox(color: AppColors.surfaceRaised);
    }
    return Image.network(
      url,
      fit: fit,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) =>
          const ColoredBox(color: AppColors.surfaceRaised),
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return const ColoredBox(
          color: AppColors.surfaceRaised,
          child: Center(
            child: SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        );
      },
    );
  }
}

class VideoCard extends StatefulWidget {
  const VideoCard({
    super.key,
    required this.video,
    required this.onTap,
    this.onChannel,
  });

  final VideoModel video;
  final VoidCallback onTap;
  final VoidCallback? onChannel;

  @override
  State<VideoCard> createState() => _VideoCardState();
}

class _VideoCardState extends State<VideoCard> {
  var _busy = false;
  var _askedStats = false;
  VideoModel? _filled;

  VideoModel get video => _filled ?? widget.video;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_askedStats) return;
    _askedStats = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadStats());
  }

  @override
  void didUpdateWidget(covariant VideoCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.video.id == widget.video.id) return;
    _filled = null;
    _askedStats = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _askedStats) return;
      _askedStats = true;
      _loadStats();
    });
  }

  Future<void> _loadStats() async {
    if (!mounted) return;
    final current = widget.video;
    if (current.duration != null &&
        current.likeCount != null &&
        current.dislikeCount != null &&
        current.commentCount != null) {
      return;
    }
    final services = YStreamScope.of(context);
    try {
      var next = await services.innertube.cardStats(current);
      if (next.dislikeCount == null) {
        final dislikes = await services.streams.dislikeCount(current.id);
        if (dislikes != null) next = next.copyWith(dislikeCount: dislikes);
      }
      if (!mounted || widget.video.id != current.id) return;
      setState(() => _filled = next);
    } catch (error) {
      debugPrint('Video card stats skipped: $error');
    }
  }

  void _openChannel() {
    if (widget.onChannel != null) {
      widget.onChannel!();
      return;
    }
    if (video.channelId.isEmpty) return;
    AppNav.to(
      ChannelScreen(channelId: video.channelId, title: video.author),
    );
  }

  Future<void> _menu(String action) async {
    if (_busy) return;
    final services = YStreamScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (action == 'later') {
      await _watchLater(services, messenger);
      return;
    }
    if (action == 'listen') {
      if (!mounted) return;
      await openPlayback(context, video, audioOnly: true);
      return;
    }
    setState(() => _busy = true);
    try {
      final resolved = await services.streams.resolve(
        video.id,
        maxHeight: services.settings.preferredHeight,
        known: video,
      );
      if (!mounted) return;
      final audioOnly = action == 'audio';
      final started = await showVideoDownloadSheet(
        context,
        resolved,
        audioOnly: audioOnly,
      );
      if (!started || !mounted) return;
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            audioOnly
                ? context.tr('audioDownloadStarted')
                : context.tr('videoDownloadStarted'),
          ),
          action: SnackBarAction(
            label: context.tr('view'),
            onPressed: () => MainNavigationScaffold.select(
              context,
              MainNavigationScaffold.downloads,
            ),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(AppFormat.friendlyError(error))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _watchLater(
    YStreamServices services,
    ScaffoldMessengerState messenger,
  ) async {
    if (!services.auth.isSignedIn) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(context.tr('signInWatchLater')),
          action: SnackBarAction(
            label: context.tr('signIn'),
            onPressed: () {
              if (!mounted) return;
              AppNav.to(const AuthWebViewScreen());
            },
          ),
        ),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      await services.innertube.addToWatchLater(video.id);
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(context.tr('savedWatchLater'))),
      );
    } catch (error) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(AppFormat.friendlyError(error))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final views = video.viewCount != null && video.viewCount! > 0
        ? context.tr('views', {
            'count': AppFormat.compactCount(video.viewCount),
          })
        : '';
    final published = video.publishedLabel;
    final date = published.isEmpty || published.toLowerCase().contains('view')
        ? ''
        : published;
    final meta = [
      if (video.duration != null) AppFormat.clock(video.duration),
      if (views.isNotEmpty) views,
      if (date.isNotEmpty) date,
    ].join(' · ');
    final initial = video.author.trim().isEmpty
        ? '?'
        : video.author.trim().substring(0, 1).toUpperCase();

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: widget.onTap,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    YStreamImage(url: video.thumbnailUrl),
                    if (video.isLive)
                      const Positioned(left: 10, top: 10, child: _LiveBadge())
                    else if (video.duration != null)
                      Positioned(
                        right: 10,
                        bottom: 10,
                        child: _TimeBadge(
                          label: AppFormat.clock(video.duration),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onTap: _openChannel,
                child: CircleAvatar(
                  radius: 18,
                  backgroundColor: AppColors.surfaceRaised,
                  backgroundImage: video.channelAvatarUrl.isEmpty
                      ? null
                      : NetworkImage(video.channelAvatarUrl),
                  child: video.channelAvatarUrl.isEmpty
                      ? Text(
                          initial,
                          style: const TextStyle(
                            color: AppColors.cyan,
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        )
                      : null,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: GestureDetector(
                  onTap: widget.onTap,
                  behavior: HitTestBehavior.opaque,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        video.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          height: 1.25,
                        ),
                      ),
                      if (video.author.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          video.author,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ],
                      if (meta.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          meta,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                      if (_hasStats(video)) ...[
                        const SizedBox(height: 4),
                        _StatRow(video: video),
                      ],
                    ],
                  ),
                ),
              ),
              PopupMenuButton<String>(
                tooltip: context.tr('more'),
                enabled: !_busy,
                color: AppColors.surface,
                icon: Icon(
                  _busy ? Icons.hourglass_top_rounded : Icons.more_vert_rounded,
                  color: AppColors.textSecondary,
                ),
                onSelected: _menu,
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: 'listen',
                    child: Text(context.tr('audioOnly')),
                  ),
                  PopupMenuItem(
                    value: 'video',
                    child: Text(context.tr('downloadVideo')),
                  ),
                  PopupMenuItem(
                    value: 'audio',
                    child: Text(context.tr('downloadAudioLong')),
                  ),
                  PopupMenuItem(
                    value: 'later',
                    child: Text(context.tr('watchLater')),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

bool _hasStats(VideoModel video) {
  return video.likeCount != null ||
      video.dislikeCount != null ||
      video.commentCount != null;
}

class _StatRow extends StatelessWidget {
  const _StatRow({required this.video});

  final VideoModel video;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10,
      runSpacing: 4,
      children: [
        if (video.likeCount != null)
          _Stat(icon: Icons.thumb_up_outlined, value: video.likeCount!),
        if (video.dislikeCount != null)
          _Stat(icon: Icons.thumb_down_outlined, value: video.dislikeCount!),
        if (video.commentCount != null)
          _Stat(icon: Icons.mode_comment_outlined, value: video.commentCount!),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.icon, required this.value});

  final IconData icon;
  final int value;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: AppColors.textMuted),
        const SizedBox(width: 3),
        Text(
          AppFormat.compactCount(value),
          style: const TextStyle(color: AppColors.textMuted, fontSize: 12),
        ),
      ],
    );
  }
}

class _LiveBadge extends StatelessWidget {
  const _LiveBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.crimson,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        context.tr('live'),
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}

class _TimeBadge extends StatelessWidget {
  const _TimeBadge({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xCC0F0F13),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
