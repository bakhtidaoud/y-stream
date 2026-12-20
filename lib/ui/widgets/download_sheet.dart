import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/app_scope.dart';
import '../../core/constants.dart';
import '../../core/l10n.dart';
import '../../models/video_model.dart';
import '../../services/stream_extractor_service.dart';

/// Shows one download sheet with an Audio / Video switch and asks for storage.
Future<bool> showVideoDownloadSheet(
  BuildContext context,
  ResolvedPlayback playback, {
  bool audioOnly = false,
}) async {
  await _askStorage();
  if (!context.mounted) return false;
  final videos = playback.downloadQualities.isNotEmpty
      ? playback.downloadQualities
      : playback.qualities;
  final audios = playback.audioQualities;
  final choice = await showModalBottomSheet<_DownloadChoice>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (context) => _DownloadSheet(
      title: playback.video.title,
      videos: videos,
      audios: audios,
      startOnAudio: audioOnly || videos.isEmpty,
    ),
  );
  if (choice == null || !context.mounted) return false;
  await _askStorage();
  if (!context.mounted) return false;
  final downloads = YStreamScope.of(context).downloads;
  if (choice.audio) {
    await downloads.enqueue(playback.forAudio(choice.quality), audioOnly: true);
  } else {
    await downloads.enqueue(playback.forDownload(choice.quality));
  }
  return true;
}

Future<void> _askStorage() async {
  await [
    Permission.storage,
    Permission.notification,
  ].request();
}

class _DownloadChoice {
  const _DownloadChoice.video(this.quality) : audio = false;
  const _DownloadChoice.audio(this.quality) : audio = true;

  final QualityOption quality;
  final bool audio;
}

class _DownloadSheet extends StatefulWidget {
  const _DownloadSheet({
    required this.title,
    required this.videos,
    required this.audios,
    required this.startOnAudio,
  });

  final String title;
  final List<QualityOption> videos;
  final List<QualityOption> audios;
  final bool startOnAudio;

  @override
  State<_DownloadSheet> createState() => _DownloadSheetState();
}

class _DownloadSheetState extends State<_DownloadSheet> {
  late bool _audio = widget.startOnAudio;

  @override
  Widget build(BuildContext context) {
    final options = _audio ? widget.audios : widget.videos;
    final height = MediaQuery.sizeOf(context).height * 0.72;
    return Container(
      height: height,
      decoration: const BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
              child: Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: _ModeSwitch(
                audio: _audio,
                onChanged: (audio) => setState(() => _audio = audio),
              ),
            ),
            Expanded(
              child: options.isEmpty
                  ? Center(
                      child: Text(
                        _audio
                            ? context.tr('noAudioFormats')
                            : context.tr('noVideoFormats'),
                        style: const TextStyle(color: AppColors.textSecondary),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                      itemCount: options.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final option = options[index];
                        return _QualityTile(
                          option: option,
                          audio: _audio,
                          onTap: () => Navigator.pop(
                            context,
                            _audio
                                ? _DownloadChoice.audio(option)
                                : _DownloadChoice.video(option),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ModeSwitch extends StatelessWidget {
  const _ModeSwitch({required this.audio, required this.onChanged});

  final bool audio;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 48,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          _ModeButton(
            label: context.tr('video'),
            icon: Icons.smart_display_outlined,
            selected: !audio,
            onTap: () => onChanged(false),
          ),
          _ModeButton(
            label: context.tr('audio'),
            icon: Icons.graphic_eq_rounded,
            selected: audio,
            onTap: () => onChanged(true),
          ),
        ],
      ),
    );
  }
}

class _ModeButton extends StatelessWidget {
  const _ModeButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: selected ? AppColors.crimson : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 18, color: selected ? Colors.white : AppColors.textSecondary),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QualityTile extends StatelessWidget {
  const _QualityTile({
    required this.option,
    required this.audio,
    required this.onTap,
  });

  final QualityOption option;
  final bool audio;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final detail = option.detail.isEmpty
        ? (audio ? context.tr('audio') : context.tr('withAudio'))
        : option.detail;
    return Material(
      color: AppColors.background,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  audio ? Icons.audiotrack_rounded : Icons.high_quality_rounded,
                  color: AppColors.cyan,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      option.label,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.download_rounded, color: AppColors.crimson),
            ],
          ),
        ),
      ),
    );
  }
}
