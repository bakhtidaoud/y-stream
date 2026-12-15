import 'package:material_ui/material_ui.dart';

import '../../core/app_scope.dart';
import '../../core/constants.dart';
import '../../services/media_session_controller.dart';
import '../playback.dart';
import 'video_card.dart';

class MiniPlayerBar extends StatelessWidget {
  const MiniPlayerBar({super.key});

  @override
  Widget build(BuildContext context) {
    final media = YStreamScope.of(context).media;
    return ListenableBuilder(
      listenable: media,
      builder: (context, _) {
        final current = media.current;
        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          child: current == null
              ? const SizedBox(key: ValueKey('hidden'), height: 0)
              : Padding(
                  key: const ValueKey('mini'),
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: Material(
                    color: AppColors.surface,
                    elevation: 10,
                    shadowColor: const Color(0xCC000000),
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => openNowPlaying(context),
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _progress(media),
                            SizedBox(
                              height: 64,
                              child: Row(
                                children: [
                                  const SizedBox(width: 10),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: SizedBox(
                                      width: 46,
                                      height: 46,
                                      child: YStreamImage(
                                        url: current.video.thumbnailUrl,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          current.video.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          _subtitle(
                                            media,
                                            current.video.author,
                                          ),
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
                                        tooltip: playing ? 'Pause' : 'Play',
                                        onPressed: media.toggle,
                                        icon: Icon(
                                          playing
                                              ? Icons.pause_rounded
                                              : Icons.play_arrow_rounded,
                                        ),
                                        color: AppColors.cyan,
                                      );
                                    },
                                  ),
                                  IconButton(
                                    tooltip: 'Close',
                                    onPressed: media.close,
                                    icon: const Icon(Icons.close_rounded),
                                    color: AppColors.textSecondary,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
        );
      },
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
        return ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          child: LinearProgressIndicator(
            value: fraction,
            minHeight: 2,
            backgroundColor: AppColors.border,
            color: AppColors.crimson,
          ),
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
