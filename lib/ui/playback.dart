import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../controllers/network_controller.dart';
import '../core/app_nav.dart';
import '../core/app_scope.dart';
import '../core/constants.dart';
import '../core/l10n.dart';
import '../models/video_model.dart';
import '../services/settings_service.dart';
import '../services/stream_extractor_service.dart';
import 'screens/music_player_screen.dart';
import 'screens/player_screen.dart';

Future<void> openPlayback(
  BuildContext context,
  VideoModel video, {
  bool audioOnly = false,
  List<VideoModel>? queue,
}) async {
  if (!await ensureOnline(context)) return;
  if (!context.mounted) return;
  final services = YStreamScope.of(context);
  if (queue != null && queue.length > 1) {
    services.media.setQueue(queue, startId: video.id);
  } else {
    services.media.clearQueue();
  }
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    barrierColor: const Color(0x99000000),
    builder: (_) => const Center(child: CircularProgressIndicator()),
  );
  try {
    final resolved = await services.streams.resolve(
      video.id,
      maxHeight: services.settings.preferredHeight,
      known: video,
    );
    final playAudio =
        audioOnly ||
        services.settings.playbackPreference == PlaybackPreference.audioOnly;
    services.media.arm(resolved, audioOnly: playAudio);
    if (!context.mounted) return;
    AppNav.back();
    await AppNav.playback(playbackPage(playAudio));
  } catch (error) {
    services.media.clearQueue();
    if (!context.mounted) return;
    AppNav.back();
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(AppFormat.friendlyError(error))));
  }
}

Widget playbackPage(bool audioOnly) {
  return PlaybackStart(
    child: audioOnly ? const MusicPlayerScreen() : const PlayerScreen(),
  );
}

class PlaybackStart extends StatefulWidget {
  const PlaybackStart({super.key, required this.child});

  final Widget child;

  @override
  State<PlaybackStart> createState() => _PlaybackStartState();
}

class _PlaybackStartState extends State<PlaybackStart> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_start());
    });
  }

  Future<void> _start() async {
    if (!mounted) return;
    final media = YStreamScope.of(context).media;
    try {
      final started = await media.consumeArmed();
      if (!started) await media.revealPicture();
    } catch (error) {
      media.clearQueue();
      await media.close();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(AppFormat.friendlyError(error))));
      AppNav.back();
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

Future<void> openLocalTrack(
  BuildContext context,
  VideoModel track, {
  List<VideoModel>? queue,
  bool shuffle = false,
}) async {
  final path = track.localPath;
  final missingFile =
      !path.startsWith('content:') && !File(path).existsSync();
  if (path.isEmpty || missingFile) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.tr('songMissing'))),
    );
    return;
  }
  final uri = path.startsWith('content:') ? Uri.parse(path) : Uri.file(path);
  final media = YStreamScope.of(context).media;
  final items = queue == null || queue.isEmpty ? [track] : queue;
  media.setQueue(items, startId: track.id);
  if (shuffle && !media.shuffle) media.toggleShuffle();
  try {
    await media.play(
      ResolvedPlayback(
        video: track,
        playbackUrl: uri,
        playbackIncludesAudio: true,
        audioUrl: uri,
        qualities: const [],
      ),
      audioOnly: true,
    );
    if (!context.mounted) return;
    await AppNav.playback(playbackPage(true));
  } catch (error) {
    media.clearQueue();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(AppFormat.friendlyError(error))));
  }
}

Future<void> openNowPlaying(BuildContext context) async {
  final media = YStreamScope.of(context).media;
  if (!media.hasMedia) return;
  await AppNav.playback(playbackPage(media.audioOnly));
}
