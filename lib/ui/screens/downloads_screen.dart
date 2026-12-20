import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_nav.dart';
import '../../core/app_scope.dart';
import '../../core/getx.dart';
import '../../services/download_service.dart';
import '../../core/constants.dart';
import '../../core/l10n.dart';
import '../../models/download_task_model.dart';
import '../../models/video_model.dart';
import '../../services/stream_extractor_service.dart';
import '../playback.dart';
import '../widgets/app_drawer.dart';
import '../widgets/empty_state.dart';
import '../widgets/video_card.dart';
import 'main_navigation_scaffold.dart';

class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({super.key});

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      YStreamScope.of(context).downloads.restoreLocal();
    });
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          YStreamHeader(
            title: Text(
              context.tr('downloads'),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          TabBar(
            indicatorColor: Colors.white,
            labelColor: Colors.white,
            unselectedLabelColor: AppColors.textSecondary,
            dividerColor: AppColors.border,
            tabs: [
              Tab(text: context.tr('active')),
              Tab(text: context.tr('completed')),
            ],
          ),
          Expanded(
            child: GetBuilder<DownloadService>(
              builder: (downloads) {
                final active = [
                  for (final task in downloads.tasks)
                    if (task.status != DownloadStatus.completed) task,
                ];
                final done = [
                  for (final task in downloads.tasks)
                    if (task.status == DownloadStatus.completed) task,
                ];
                final canPause = active.any(
                  (task) =>
                      task.status == DownloadStatus.queued ||
                      task.status == DownloadStatus.downloading ||
                      task.status == DownloadStatus.muxing,
                );
                final canResume = active.any(
                  (task) => task.status == DownloadStatus.paused,
                );
                return TabBarView(
                  children: [
                    Column(
                      children: [
                        if (active.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                            child: Row(
                              children: [
                                TextButton(
                                  onPressed: canPause
                                      ? downloads.pauseAll
                                      : null,
                                  child: Text(context.tr('pauseAll')),
                                ),
                                TextButton(
                                  onPressed: canResume
                                      ? downloads.resumeAll
                                      : null,
                                  child: Text(context.tr('resumeAll')),
                                ),
                                TextButton(
                                  onPressed: downloads.cancelAll,
                                  child: Text(context.tr('cancelAll')),
                                ),
                              ],
                            ),
                          ),
                        Expanded(
                          child: _TaskList(
                            tasks: active,
                            completed: false,
                            empty: YStreamEmpty(
                              icon: Icons.download_rounded,
                              title: context.tr('noActiveDownloads'),
                              message: context.tr('noActiveDownloadsHint'),
                            ),
                          ),
                        ),
                      ],
                    ),
                    _TaskList(
                      tasks: done,
                      completed: true,
                      empty: YStreamEmpty(
                        icon: Icons.folder_open_rounded,
                        title: context.tr('noFinishedDownloads'),
                        message: context.tr('noFinishedDownloadsHint'),
                        actionLabel: context.tr('browse'),
                        onAction: () =>
                            MainNavigationScaffold.select(
                              context,
                              MainNavigationScaffold.home,
                            ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _TaskList extends StatelessWidget {
  const _TaskList({
    required this.tasks,
    required this.empty,
    required this.completed,
  });

  final List<DownloadTaskModel> tasks;
  final Widget empty;
  final bool completed;

  @override
  Widget build(BuildContext context) {
    if (tasks.isEmpty) return empty;
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
      itemCount: tasks.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) =>
          _TaskTile(task: tasks[index], completed: completed),
    );
  }
}

class _TaskTile extends StatelessWidget {
  const _TaskTile({required this.task, required this.completed});

  final DownloadTaskModel task;
  final bool completed;

  @override
  Widget build(BuildContext context) {
    final active =
        task.status == DownloadStatus.downloading ||
        task.status == DownloadStatus.muxing ||
        task.status == DownloadStatus.queued ||
        task.status == DownloadStatus.paused;
    final speed = task.speedBytesPerSecond <= 0
        ? ''
        : '${AppFormat.bytes(task.speedBytesPerSecond)}/s';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: 72,
              height: 48,
              child: YStreamImage(url: task.thumbnailUrl),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(task.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 4),
                Text(
                  _label(context, task, speed),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
                if (active && task.status != DownloadStatus.queued) ...[
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: task.progress.clamp(0, 1),
                    color: AppColors.cyan,
                    backgroundColor: AppColors.border,
                  ),
                ],
              ],
            ),
          ),
          if (active) ...[
            if (task.status == DownloadStatus.paused)
              IconButton(
                tooltip: context.tr('resume'),
                onPressed: () =>
                    YStreamScope.of(context).downloads.resume(task.id),
                icon: const Icon(Icons.play_arrow_rounded),
              )
            else if (task.status == DownloadStatus.downloading ||
                task.status == DownloadStatus.muxing ||
                task.status == DownloadStatus.queued)
              IconButton(
                tooltip: context.tr('pause'),
                onPressed: () =>
                    YStreamScope.of(context).downloads.pause(task.id),
                icon: const Icon(Icons.pause_rounded),
              ),
            IconButton(
              tooltip: context.tr('cancel'),
              onPressed: () =>
                  YStreamScope.of(context).downloads.cancel(task.id),
              icon: const Icon(Icons.close_rounded),
            ),
          ] else if (completed) ...[
            IconButton(
              tooltip: context.tr('play'),
              onPressed: () => _play(context),
              icon: const Icon(Icons.play_arrow_rounded, color: AppColors.cyan),
            ),
            IconButton(
              tooltip: context.tr('share'),
              onPressed: () => _share(context),
              icon: const Icon(Icons.share_rounded),
            ),
            IconButton(
              tooltip: context.tr('delete'),
              onPressed: () => _delete(context),
              icon: const Icon(Icons.delete_outline_rounded),
            ),
          ],
        ],
      ),
    );
  }

  String _label(BuildContext context, DownloadTaskModel task, String speed) {
    switch (task.status) {
      case DownloadStatus.queued:
        return context.tr('queued');
      case DownloadStatus.downloading:
        final amount = AppFormat.bytes(task.receivedBytes);
        return speed.isEmpty
            ? context.tr('downloadingAmount', {'amount': amount})
            : '$amount · $speed';
      case DownloadStatus.muxing:
        return speed.isEmpty
            ? context.tr('merging')
            : context.tr('mergingSpeed', {'speed': speed});
      case DownloadStatus.paused:
        return context.tr('paused');
      case DownloadStatus.completed:
        return _audio(task.outputPath)
            ? context.tr('audio')
            : context.tr('video');
      case DownloadStatus.failed:
        final error = task.error;
        if (error == null || error.isEmpty) return context.tr('failed');
        if (error == 'Download interrupted') {
          return context.tr('downloadInterrupted');
        }
        return error;
      case DownloadStatus.canceled:
        return context.tr('canceled');
    }
  }

  Future<void> _play(BuildContext context) async {
    final path = task.outputPath;
    if (path == null || !File(path).existsSync()) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('fileMissing'))),
      );
      return;
    }
    final audio = _audio(path);
    final file = Uri.file(path);
    final services = YStreamScope.of(context);
    final playback = ResolvedPlayback(
      video: VideoModel(
        id: task.videoId,
        title: task.title,
        author: task.author,
        channelId: '',
        thumbnailUrl: task.thumbnailUrl,
      ),
      playbackUrl: file,
      playbackIncludesAudio: true,
      audioUrl: audio ? file : null,
      qualities: const [],
    );
    await services.media.play(playback, audioOnly: audio);
    if (!context.mounted) return;
    await AppNav.playback(playbackPage(audio));
  }

  Future<void> _share(BuildContext context) async {
    final path = task.outputPath;
    if (path == null) return;
    try {
      await const MethodChannel(AppConstants.sessionChannel)
          .invokeMethod<void>('shareFile', {'path': path});
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(AppFormat.friendlyError(error))));
    }
  }

  Future<void> _delete(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(context.tr('deleteDownload')),
        content: Text(context.tr('deleteDownloadHint')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.tr('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.tr('delete')),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await YStreamScope.of(context).downloads.delete(task.id);
  }
}

bool _audio(String? path) => AppFormat.isLocalAudioPath(path);
