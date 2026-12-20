import 'package:material_ui/material_ui.dart';

import '../../controllers/local_music_controller.dart';
import '../../core/constants.dart';
import '../../core/l10n.dart';
import '../../core/getx.dart';
import '../../models/video_model.dart';
import '../playback.dart';
import '../widgets/empty_state.dart';


class LocalMusicScreen extends StatefulWidget {
  const LocalMusicScreen({super.key});

  @override
  State<LocalMusicScreen> createState() => _LocalMusicScreenState();
}

class _LocalMusicScreenState extends State<LocalMusicScreen> {
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Get.find<LocalMusicController>().load();
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _play(VideoModel track, List<VideoModel> queue) async {
    await openLocalTrack(context, track, queue: queue);
  }

  Future<void> _shuffle(List<VideoModel> queue) async {
    if (queue.isEmpty) return;
    final copy = [...queue]..shuffle();
    await openLocalTrack(context, copy.first, queue: copy, shuffle: true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(context.tr('localMusic')),
        actions: [
          IconButton(
            tooltip: context.tr('addFiles'),
            onPressed: () => Get.find<LocalMusicController>().addFiles(),
            icon: const Icon(Icons.library_add_rounded),
          ),
          IconButton(
            tooltip: context.tr('refresh'),
            onPressed: () => Get.find<LocalMusicController>().load(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: GetBuilder<LocalMusicController>(
        builder: (library) {
          final tracks = library.visible;
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: TextField(
                  controller: _search,
                  onChanged: library.setQuery,
                  decoration: InputDecoration(
                    hintText: context.tr('searchSongs'),
                    prefixIcon: const Icon(Icons.search_rounded),
                  ),
                ),
              ),
              if (tracks.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Row(
                    children: [
                      Text(
                        context.tr('songsCount', {
                          'count': '${tracks.length}',
                        }),
                        style: const TextStyle(color: AppColors.textSecondary),
                      ),
                      const Spacer(),
                      TextButton.icon(
                        onPressed: () => _shuffle(tracks),
                        icon: const Icon(Icons.shuffle_rounded),
                        label: Text(context.tr('shuffle')),
                      ),
                    ],
                  ),
                ),
              Expanded(child: _body(library, tracks)),
            ],
          );
        },
      ),
    );
  }

  Widget _body(LocalMusicController library, List<VideoModel> tracks) {
    if (library.loading && library.tracks.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (tracks.isEmpty) {
      return YStreamEmpty(
        icon: Icons.library_music_rounded,
        title: library.query.trim().isEmpty
            ? context.tr('noLocalSongs')
            : context.tr('noMatchingSongs'),
        message: library.error ?? context.tr('localSongsHint'),
        actionLabel: library.error == null
            ? context.tr('addFiles')
            : context.tr('tryAgain'),
        onAction: library.error == null ? library.addFiles : library.load,
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      itemCount: tracks.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final track = tracks[index];
        return _TrackTile(
          track: track,
          onTap: () => _play(track, tracks),
        );
      },
    );
  }
}

class _TrackTile extends StatelessWidget {
  const _TrackTile({required this.track, required this.onTap});

  final VideoModel track;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final duration = AppFormat.clock(track.duration);
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: AppColors.surfaceRaised,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.music_note_rounded,
                  color: AppColors.cyan,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      track.author,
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
              if (duration.isNotEmpty)
                Text(
                  duration,
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 12,
                  ),
                ),
              const SizedBox(width: 4),
              const Icon(Icons.play_arrow_rounded, color: AppColors.crimson),
            ],
          ),
        ),
      ),
    );
  }
}
