import 'package:material_ui/material_ui.dart';

import '../../controllers/network_controller.dart';
import '../../core/app_scope.dart';
import '../../core/constants.dart';
import '../../core/l10n.dart';
import '../../models/video_model.dart';
import '../../services/search_service.dart';
import '../../services/settings_service.dart';
import '../playback.dart';
import '../widgets/empty_state.dart';
import '../widgets/video_card.dart';

class PlaylistScreen extends StatefulWidget {
  const PlaylistScreen({super.key, required this.playlistId, this.title = ''});

  final String playlistId;
  final String title;

  @override
  State<PlaylistScreen> createState() => _PlaylistScreenState();
}

class _PlaylistScreenState extends State<PlaylistScreen> {
  PlaylistDetails? _details;
  var _loading = true;
  var _downloadingAll = false;
  String? _busyId;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  Future<void> _load() async {
    if (!await ensureOnline(context)) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = context.tr('noInternetDot');
      });
      return;
    }
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final details = await YStreamScope.of(context).search
          .playlist(widget.playlistId);
      if (!mounted) return;
      setState(() {
        _details = details;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = AppFormat.friendlyError(error);
      });
    }
  }

  Future<void> _playAll(List<VideoModel> videos) async {
    if (videos.isEmpty) return;
    await openPlayback(context, videos.first, queue: videos);
  }

  Future<void> _downloadAll(List<VideoModel> videos) async {
    if (videos.isEmpty || _downloadingAll) return;
    final services = YStreamScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _downloadingAll = true);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          context.tr('queuingDownloads', {'count': '${videos.length}'}),
        ),
      ),
    );
    var failed = 0;
    for (final video in videos) {
      try {
        final resolved = await services.streams.resolve(
          video.id,
          maxHeight: services.settings.preferredHeight,
        );
        await services.downloads.enqueue(
          resolved,
          audioOnly:
              services.settings.downloadPreference ==
              DownloadPreference.audioOnly,
        );
      } catch (_) {
        failed++;
      }
    }
    if (!mounted) return;
    setState(() => _downloadingAll = false);
    if (failed > 0) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(context.tr('downloadsFailed', {'count': '$failed'})),
        ),
      );
    }
  }

  Future<void> _downloadOne(VideoModel video, bool audioOnly) async {
    if (_busyId != null) return;
    final services = YStreamScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busyId = video.id);
    try {
      final resolved = await services.streams.resolve(
        video.id,
        maxHeight: services.settings.preferredHeight,
      );
      if (!mounted) return;
      await services.downloads.enqueue(resolved, audioOnly: audioOnly);
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            audioOnly
                ? context.tr('audioDownloadStarted')
                : context.tr('videoDownloadStarted'),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(AppFormat.friendlyError(error))),
      );
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final details = _details;
    final title = details?.playlist.title ?? widget.title;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        title: Text(
          title.isEmpty ? context.tr('playlist') : title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: _loading
          ? const _PlaylistSkeleton()
          : details == null
          ? YStreamEmpty(
              icon: Icons.queue_music_rounded,
              title: context.tr('playlist'),
              message: _error ?? context.tr('playlistUnavailable'),
              actionLabel: context.tr('tryAgain'),
              onAction: _load,
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
              itemCount: details.videos.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) return _header(details);
                final video = details.videos[index - 1];
                return _row(details.videos, video, index);
              },
            ),
    );
  }

  Widget _header(PlaylistDetails details) {
    final playlist = details.playlist;
    final videos = details.videos;
    final thumb = playlist.thumbnailUrl.isNotEmpty
        ? playlist.thumbnailUrl
        : (videos.isEmpty ? '' : videos.first.thumbnailUrl);
    final count = playlist.videoCount ?? videos.length;
    final title = playlist.title.isEmpty ? widget.title : playlist.title;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  YStreamImage(url: thumb),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color(0x220F0F13), Color(0xE60F0F13)],
                      ),
                    ),
                  ),
                  PositionedDirectional(
                    start: 14,
                    top: 14,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xCC0F0F13),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Text(
                        context.tr('playlist').toUpperCase(),
                        style: const TextStyle(
                          color: AppColors.cyan,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.1,
                        ),
                      ),
                    ),
                  ),
                  PositionedDirectional(
                    start: 16,
                    end: 16,
                    bottom: 16,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title.isEmpty ? context.tr('playlist') : title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 24,
                            height: 1.15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (playlist.author.isNotEmpty)
                              _MetaChip(
                                icon: Icons.person_rounded,
                                label: playlist.author,
                              ),
                            _MetaChip(
                              icon: Icons.playlist_play_rounded,
                              label: context.tr('videosCount', {
                                'count': '$count',
                              }),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (playlist.description.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              playlist.description.trim(),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.textSecondary,
                height: 1.35,
              ),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: videos.isEmpty ? null : () => _playAll(videos),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.crimson,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text(context.tr('playAll')),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: videos.isEmpty || _downloadingAll
                      ? null
                      : () => _downloadAll(videos),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.textPrimary,
                    minimumSize: const Size.fromHeight(48),
                    side: const BorderSide(color: Color(0x6600E5FF)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  icon: _downloadingAll
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.download_rounded),
                  label: Text(
                    _downloadingAll
                        ? context.tr('queuing')
                        : context.tr('downloadAll'),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _row(List<VideoModel> videos, VideoModel video, int number) {
    final busy = _busyId == video.id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: AppColors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openPlayback(context, video, queue: videos),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
            child: Row(
              children: [
                SizedBox(
                  width: 28,
                  child: Text(
                    number.toString().padLeft(2, '0'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    width: 118,
                    height: 66,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        YStreamImage(url: video.thumbnailUrl),
                        if (video.duration != null)
                          PositionedDirectional(
                            end: 6,
                            bottom: 6,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xCC0F0F13),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                AppFormat.clock(video.duration),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        video.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontWeight: FontWeight.w700,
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
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (busy)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12),
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                else
                  PopupMenuButton<String>(
                    tooltip: context.tr('download'),
                    color: AppColors.surfaceRaised,
                    icon: const Icon(
                      Icons.download_rounded,
                      color: AppColors.cyan,
                    ),
                    onSelected: (action) =>
                        _downloadOne(video, action == 'audio'),
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        value: 'video',
                        child: Text(context.tr('downloadVideo')),
                      ),
                      PopupMenuItem(
                        value: 'audio',
                        child: Text(context.tr('downloadAudio')),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xCC16161E),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: AppColors.cyan),
          const SizedBox(width: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 180),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PlaylistSkeleton extends StatelessWidget {
  const _PlaylistSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      children: [
        Container(
          height: 196,
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppColors.border),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: Container(
                height: 48,
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Container(
                height: 48,
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        for (var i = 0; i < 5; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Container(
              height: 86,
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.border),
              ),
            ),
          ),
      ],
    );
  }
}
