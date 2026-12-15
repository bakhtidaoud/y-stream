import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/app_scope.dart';
import '../core/constants.dart';
import '../models/video_model.dart';
import '../services/settings_service.dart';
import 'screens/music_player_screen.dart';
import 'screens/player_screen.dart';

Future<void> openPlayback(
  BuildContext context,
  VideoModel video, {
  bool audioOnly = false,
  List<VideoModel>? queue,
}) async {
  final services = YStreamScope.of(context);
  final navigator = Navigator.of(context);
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
    navigator.pop();
    await navigator.push(playbackRoute(playAudio));
  } catch (error) {
    services.media.clearQueue();
    if (!context.mounted) return;
    navigator.pop();
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(AppFormat.friendlyError(error))));
  }
}

PageRouteBuilder<void> playbackRoute(bool audioOnly) {
  return PageRouteBuilder<void>(
    transitionDuration: const Duration(milliseconds: 280),
    reverseTransitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (context, animation, secondary) => PlaybackStart(
      child: audioOnly ? const MusicPlayerScreen() : const PlayerScreen(),
    ),
    transitionsBuilder: (context, animation, secondary, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
      );
      return SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 1),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      );
    },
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
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

Future<void> openNowPlaying(BuildContext context) async {
  final media = YStreamScope.of(context).media;
  if (!media.hasMedia) return;
  await Navigator.of(context).push(playbackRoute(media.audioOnly));
}
