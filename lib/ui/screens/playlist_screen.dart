import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../controllers/network_controller.dart';
import '../../core/app_scope.dart';
import '../../core/constants.dart';
import '../../core/l10n.dart';
import '../../models/video_model.dart';
import '../../services/search_service.dart';
import '../../services/settings_service.dart';
import '../playback.dart';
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
        title: Text(title.isEmpty ? context.tr('playlist') : title),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : details == null
          ? Center(
              child: Text(
                _error ?? context.tr('playlistUnavailable'),
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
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
      padding: const EdgeInsets.only(bottom: 16),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: SizedBox(
          height: 248,
          child: Stack(
            fit: StackFit.expand,
            children: [
              YStreamImage(url: thumb),
              BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                child: const ColoredBox(color: Color(0x9916161E)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title.isEmpty ? context.tr('playlist') : title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const Spacer(),
                    if (playlist.author.isNotEmpty)
                      Text(
                        playlist.author,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppColors.cyan,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    const SizedBox(height: 4),
                    Text(
                      context.tr('videosCount', {'count': '$count'}),
                      style: const TextStyle(color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: videos.isEmpty
                                ? null
                                : () => _playAll(videos),
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.crimson,
                              foregroundColor: Colors.white,
                            ),
                            icon: const Icon(Icons.play_arrow_rounded),
                            label: Text(context.tr('playAll')),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: videos.isEmpty || _downloadingAll
                                ? null
                                : () => _downloadAll(videos),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.white,
                              side: const BorderSide(color: AppColors.cyan),
                            ),
                            icon: const Icon(Icons.download_rounded),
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
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(List<VideoModel> videos, VideoModel video, int number) {
    final meta = [
      if (video.author.isNotEmpty) video.author,
      if (video.duration != null) AppFormat.clock(video.duration),
    ].join(' · ');
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(vertical: 4),
      leading: SizedBox(
        width: 28,
        child: Text(
          '$number',
          style: const TextStyle(
            color: AppColors.textMuted,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      title: Text(video.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: meta.isEmpty
          ? null
          : Text(
              meta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: AppColors.textSecondary),
            ),
      trailing: PopupMenuButton<String>(
        tooltip: context.tr('download'),
        enabled: _busyId != video.id,
        onSelected: (action) => _downloadOne(video, action == 'audio'),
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
      onTap: () => openPlayback(context, video, queue: videos),
    );
  }
}
