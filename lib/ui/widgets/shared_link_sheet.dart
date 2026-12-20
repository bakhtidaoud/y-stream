import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../controllers/network_controller.dart';
import '../../core/app_nav.dart';
import '../../core/app_scope.dart';
import '../../core/constants.dart';
import '../../core/l10n.dart';
import '../../core/youtube_link.dart';
import '../../models/video_model.dart';
import '../../services/youtube_mappers.dart';
import '../playback.dart';
import '../screens/playlist_screen.dart';
import 'download_sheet.dart';
import 'video_card.dart';

const _session = MethodChannel(AppConstants.sessionChannel);

/// Opens Play and Download for a YouTube link shared or opened into Y-STREAM.
Future<void> handleSharedYoutubeLink(BuildContext context, String raw) async {
  final target = parseSharedYoutube(raw);
  if (target == null) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.tr('shareYoutubeLink'))),
    );
    return;
  }
  final videoId = target.videoId;
  if (videoId == null) {
    final playlistId = target.playlistId;
    if (playlistId == null) return;
    await AppNav.to(PlaylistScreen(playlistId: playlistId));
    return;
  }
  if (!context.mounted) return;
  final host = context;
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppColors.surface,
    showDragHandle: true,
    builder: (context) => _SharedLinkSheet(videoId: videoId, host: host),
  );
}

Future<String?> takeSharedYoutubeLink() {
  return _session.invokeMethod<String>('takeSharedLink');
}

void listenForSharedYoutubeLinks(
  void Function(String link) onLink, {
  void Function(String action)? onPlaybackAction,
  void Function(bool active)? onPictureInPicture,
}) {
  _session.setMethodCallHandler((call) async {
    if (call.method == 'onPip') {
      onPictureInPicture?.call(call.arguments == true);
      return;
    }
    if (call.method == 'onPlaybackAction') {
      final action = call.arguments;
      if (action is String && action.isNotEmpty) onPlaybackAction?.call(action);
      return;
    }
    if (call.method != 'onSharedLink') return;
    final link = await takeSharedYoutubeLink();
    if (link != null && link.isNotEmpty) onLink(link);
  });
}

class _SharedLinkSheet extends StatefulWidget {
  const _SharedLinkSheet({required this.videoId, required this.host});

  final String videoId;
  final BuildContext host;

  @override
  State<_SharedLinkSheet> createState() => _SharedLinkSheetState();
}

class _SharedLinkSheetState extends State<_SharedLinkSheet> {
  VideoModel? _video;
  var _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  Future<void> _load() async {
    try {
      final video = await YStreamScope.of(context).youtube.videos.get(
        widget.videoId,
      );
      if (!mounted) return;
      setState(() => _video = mapVideo(video));
    } catch (error) {
      debugPrint('Shared video details skipped: $error');
      if (!mounted) return;
      setState(() {
        _video = VideoModel(
          id: widget.videoId,
          title: context.tr('youtubeVideo'),
          author: '',
          channelId: '',
          thumbnailUrl: 'https://i.ytimg.com/vi/${widget.videoId}/hqdefault.jpg',
        );
      });
    }
  }

  VideoModel get _current {
    return _video ??
        VideoModel(
          id: widget.videoId,
          title: context.tr('youtubeVideo'),
          author: '',
          channelId: '',
          thumbnailUrl: 'https://i.ytimg.com/vi/${widget.videoId}/hqdefault.jpg',
        );
  }

  Future<void> _play() async {
    final video = _current;
    final host = widget.host;
    Navigator.pop(context);
    if (!host.mounted) return;
    await openPlayback(host, video);
  }

  Future<void> _download() async {
    if (_busy) return;
    if (!await ensureOnline(context)) return;
    if (!mounted) return;
    setState(() => _busy = true);
    final services = YStreamScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final resolved = await services.streams.resolve(
        widget.videoId,
        maxHeight: services.settings.preferredHeight,
        known: _video,
      );
      if (!mounted) return;
      final started = await showVideoDownloadSheet(context, resolved);
      if (!mounted) return;
      if (started) {
        Navigator.pop(context);
        messenger.showSnackBar(
          SnackBar(content: Text(context.tr('downloadStarted'))),
        );
      }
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
    final video = _current;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: SizedBox(
                    width: 112,
                    height: 63,
                    child: YStreamImage(url: video.thumbnailUrl),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        video.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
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
              ],
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: _busy ? null : _play,
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text(context.tr('play')),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _busy ? null : _download,
              icon: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.download_rounded),
              label: Text(context.tr('download')),
            ),
          ],
        ),
      ),
    );
  }
}
