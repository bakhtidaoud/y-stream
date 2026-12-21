import 'dart:async';
import 'dart:io';

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:ffmpeg_kit_flutter_new/statistics.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/constants.dart';
import '../core/crypto_utils.dart';
import '../core/getx.dart';
import '../models/download_task_model.dart';
import 'browse_cache.dart';
import 'settings_service.dart';
import 'stream_extractor_service.dart';

class _SavedJob {
  const _SavedJob(this.playback, this.audioOnly);

  final ResolvedPlayback playback;
  final bool audioOnly;
}

class _DownloadStop implements Exception {
  const _DownloadStop.paused() : paused = true;
  const _DownloadStop.canceled() : paused = false;

  final bool paused;
}

class DownloadService extends GetxController {
  DownloadService(this._settings, this._cache);

  final SettingsService _settings;
  final BrowseCache _cache;
  final Map<String, _SavedJob> _jobs = {};
  final Set<String> _paused = {};
  final Map<String, DownloadTaskModel> _tasks = {};
  final List<String> _order = [];
  final Map<String, List<http.Client>> _clients = {};
  final Map<String, _SpeedSample> _speeds = {};
  final Map<String, int> _sessions = {};
  final Set<String> _canceled = {};
  DateTime _lastNotify = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastSystemNotify = DateTime.fromMillisecondsSinceEpoch(0);

  List<DownloadTaskModel> get tasks => [for (final id in _order) _tasks[id]!];

  Future<void> enqueue(
    ResolvedPlayback playback, {
    bool audioOnly = false,
  }) async {
    await _prepareAccess();
    final audioSource =
        playback.preferredAudioUrl ??
        playback.downloadAudioUrl ??
        playback.audioUrl;
    if (audioOnly) {
      if (audioSource == null) {
        throw StateError('This video has no audio stream.');
      }
    } else if (playback.downloadVideoUrl == null) {
      throw StateError('This video has no downloadable stream.');
    }
    final id = CryptoUtils.sha256Hex(
      '${playback.video.id}:${DateTime.now().microsecondsSinceEpoch}',
    ).substring(0, 12);
    final task = DownloadTaskModel(
      id: id,
      videoId: playback.video.id,
      title: playback.video.title,
      author: playback.video.author,
      thumbnailUrl: playback.video.thumbnailUrl,
    );
    _order.insert(0, id);
    _tasks[id] = task;
    _jobs[id] = _SavedJob(playback, audioOnly);
    update();
    unawaited(_run(id, playback, audioOnly: audioOnly));
  }

  Future<void> pause(String id) async {
    final task = _tasks[id];
    if (task == null || !_canPause(task.status)) return;
    _paused.add(id);
    _closeClients(id);
    final sessionId = _sessions.remove(id);
    if (sessionId != null) await FFmpegKit.cancel(sessionId);
    _put(
      task.copyWith(status: DownloadStatus.paused, speedBytesPerSecond: 0),
      force: true,
    );
  }

  Future<void> resume(String id) async {
    final job = _jobs[id];
    final task = _tasks[id];
    if (job == null || task == null || task.status != DownloadStatus.paused) {
      return;
    }
    _paused.remove(id);
    _canceled.remove(id);
    _put(task.copyWith(status: DownloadStatus.queued), force: true);
    unawaited(_run(id, job.playback, audioOnly: job.audioOnly));
  }

  Future<void> pauseAll() async {
    final ids = [
      for (final task in tasks)
        if (_canPause(task.status)) task.id,
    ];
    for (final id in ids) {
      await pause(id);
    }
  }

  Future<void> resumeAll() async {
    final ids = [
      for (final task in tasks)
        if (task.status == DownloadStatus.paused) task.id,
    ];
    for (final id in ids) {
      await resume(id);
    }
  }

  Future<void> cancelAll() async {
    final ids = [
      for (final task in tasks)
        if (task.status != DownloadStatus.completed &&
            task.status != DownloadStatus.canceled)
          task.id,
    ];
    for (final id in ids) {
      await cancel(id);
    }
    await cleanOrphanedParts();
  }

  Future<void> restoreLocal() async {
    try {
      final saved = await _cache.readDownloads();
      for (final task in saved) {
        if (_tasks.containsKey(task.id)) continue;
        final restored = _restored(task);
        if (restored == null) continue;
        _order.add(restored.id);
        _tasks[restored.id] = restored;
      }
      await _scanSavedFiles();
      update();
      await _rememberTasks();
      await cleanOrphanedParts();
    } catch (error) {
      debugPrint('Download restore skipped: $error');
    }
  }

  DownloadTaskModel? _restored(DownloadTaskModel task) {
    final path = task.outputPath;
    if (task.status == DownloadStatus.completed) {
      if (path == null || !File(path).existsSync()) return null;
      return task;
    }
    if (task.status == DownloadStatus.canceled) return null;
    if (task.status == DownloadStatus.failed ||
        task.status == DownloadStatus.paused) {
      return task;
    }
    return task.copyWith(
      status: DownloadStatus.failed,
      error: 'Download interrupted',
      speedBytesPerSecond: 0,
    );
  }

  Future<void> _scanSavedFiles() async {
    final root = await _directory();
    if (!await root.exists()) return;
    final known = <String>{
      for (final task in _tasks.values)
        if (task.outputPath != null) task.outputPath!,
    };
    await for (final entity in root.list(followLinks: false)) {
      if (entity is! File) continue;
      final path = entity.path;
      if (known.contains(path) || !_savedMedia(path)) continue;
      final name = entity.uri.pathSegments.isEmpty
          ? 'Download'
          : entity.uri.pathSegments.last;
      final dot = name.lastIndexOf('.');
      final title = dot <= 0 ? name : name.substring(0, dot);
      final id = 'file-${path.hashCode.toRadixString(16)}';
      if (_tasks.containsKey(id)) continue;
      _order.add(id);
      _tasks[id] = DownloadTaskModel(
        id: id,
        videoId: id,
        title: title,
        author: '',
        status: DownloadStatus.completed,
        progress: 1,
        outputPath: path,
      );
      known.add(path);
    }
  }

  bool _savedMedia(String path) {
    final lower = path.toLowerCase();
    if (AppFormat.isLocalAudioPath(lower)) return true;
    return lower.endsWith('.mp4') ||
        lower.endsWith('.webm') ||
        lower.endsWith('.mkv') ||
        lower.endsWith('.mov');
  }

  Future<void> cleanOrphanedParts() async {
    try {
      final root = await _directory();
      final parts = Directory('${root.path}${Platform.pathSeparator}.parts');
      if (!await parts.exists()) return;
      await for (final entity in parts.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.isEmpty
            ? ''
            : entity.uri.pathSegments.last;
        final dot = name.indexOf('.');
        final id = dot <= 0 ? name : name.substring(0, dot);
        if (_keepPart(id)) continue;
        await _deleteQuietly(entity);
      }
    } catch (error) {
      debugPrint('Temp cleanup skipped: $error');
    }
  }

  Future<void> delete(String id) async {
    final task = _tasks[id];
    if (task == null) return;
    if (task.status != DownloadStatus.completed) await cancel(id);
    _tasks.remove(id);
    _order.remove(id);
    _jobs.remove(id);
    _paused.remove(id);
    _speeds.remove(id);
    final path = task.outputPath;
    if (path != null) await _deleteQuietly(File(path));
    update();
    unawaited(_rememberTasks());
  }

  Future<void> cancel(String id) async {
    _canceled.add(id);
    _paused.remove(id);
    _jobs.remove(id);
    final clients = _clients.remove(id);
    if (clients != null) {
      for (final client in clients) {
        client.close();
      }
    }
    final sessionId = _sessions.remove(id);
    if (sessionId != null) {
      await FFmpegKit.cancel(sessionId);
    }
    final task = _tasks[id];
    if (task != null && task.status != DownloadStatus.completed) {
      _put(task.copyWith(status: DownloadStatus.canceled), force: true);
    }
  }

  Future<void> disposeService() async {
    for (final clients in _clients.values) {
      for (final client in clients) {
        client.close();
      }
    }
    _clients.clear();
  }

  Future<void> _run(
    String id,
    ResolvedPlayback playback, {
    bool audioOnly = false,
  }) async {
    Directory? work;
    try {
      _throwIfStopped(id);
      final root = await _directory();
      if (audioOnly) {
        await _saveAudio(id, playback, root);
        return;
      }
      work = Directory('${root.path}${Platform.pathSeparator}.parts');
      await work.create(recursive: true);
      final videoUrl = playback.downloadVideoUrl;
      if (videoUrl == null) throw StateError('Missing video stream');

      if (playback.downloadAudioUrl != null) {
        await _saveHighRes(id, playback, root);
        return;
      }

      final output = _outputFile(
        root,
        playback.video.title,
        playback.downloadVideoExtension,
        id,
      );
      await _download(
        id,
        videoUrl,
        output,
        onProgress: (progress, received, total) {
          _put(
            _tasks[id]!.copyWith(
              status: DownloadStatus.downloading,
              progress: progress,
              receivedBytes: received,
              totalBytes: total,
              speedBytesPerSecond: _noteSpeed(id, received),
            ),
          );
        },
      );
      _put(
        _tasks[id]!.copyWith(
          status: DownloadStatus.completed,
          progress: 1,
          outputPath: output.path,
        ),
        force: true,
      );
    } on _DownloadStop catch (stop) {
      await _settleStop(id, stop);
    } catch (error) {
      if (_paused.contains(id)) {
        await _settleStop(id, const _DownloadStop.paused());
        return;
      }
      if (_canceled.contains(id)) return;
      debugPrint('Download failed: $error');
      final task = _tasks[id];
      if (task != null) {
        _put(
          task.copyWith(
            status: DownloadStatus.failed,
            error: AppFormat.friendlyError(error),
          ),
          force: true,
        );
      }
    }
  }

  Future<void> _saveHighRes(
    String id,
    ResolvedPlayback playback,
    Directory root,
  ) async {
    final videoUrl = playback.downloadVideoUrl;
    final audioUrl = playback.downloadAudioUrl;
    if (videoUrl == null || audioUrl == null) {
      throw StateError('Missing high-resolution streams');
    }
    final work = Directory('${root.path}${Platform.pathSeparator}.parts');
    await work.create(recursive: true);
    final videoPart = File(
      '${work.path}${Platform.pathSeparator}$id.${playback.downloadVideoExtension}',
    );
    final audioPart = File(
      '${work.path}${Platform.pathSeparator}$id.${playback.downloadAudioExtension}',
    );
    final outputExtension = _muxExtension(
      playback.downloadVideoExtension,
      playback.downloadAudioExtension,
    );
    final output = _outputFile(root, playback.video.title, outputExtension, id);
    var videoReceived = 0;
    var videoTotal = 0;
    var audioReceived = 0;
    var audioTotal = 0;
    void report() {
      final received = videoReceived + audioReceived;
      final total = videoTotal + audioTotal;
      final progress = total <= 0
          ? 0.0
          : (received / total).clamp(0.0, 1.0).toDouble() * 0.9;
      _put(
        _tasks[id]!.copyWith(
          status: DownloadStatus.downloading,
          progress: progress,
          receivedBytes: received,
          totalBytes: total,
          speedBytesPerSecond: _noteSpeed(id, received),
        ),
      );
    }

    try {
      await Future.wait([
        _download(
          id,
          videoUrl,
          videoPart,
          onProgress: (progress, received, total) {
            videoReceived = received;
            videoTotal = total;
            report();
          },
        ),
        _download(
          id,
          audioUrl,
          audioPart,
          onProgress: (progress, received, total) {
            audioReceived = received;
            audioTotal = total;
            report();
          },
        ),
      ]);
      _throwIfStopped(id);
      if (!await videoPart.exists() ||
          await videoPart.length() == 0 ||
          !await audioPart.exists() ||
          await audioPart.length() == 0) {
        throw const HttpException('Download incomplete');
      }
      await _mux(
        id: id,
        videoPath: videoPart.path,
        audioPath: audioPart.path,
        outputPath: output.path,
        extension: outputExtension,
        duration: playback.video.duration,
      );
      _put(
        _tasks[id]!.copyWith(
          status: DownloadStatus.completed,
          progress: 1,
          outputPath: output.path,
          speedBytesPerSecond: 0,
        ),
        force: true,
      );
    } finally {
      if (!_paused.contains(id)) {
        await _deleteQuietly(videoPart);
        await _deleteQuietly(audioPart);
      }
    }
  }

  Future<void> _saveAudio(
    String id,
    ResolvedPlayback playback,
    Directory root,
  ) async {
    final url =
        playback.preferredAudioUrl ??
        playback.downloadAudioUrl ??
        playback.audioUrl;
    if (url == null) throw StateError('This video has no audio stream.');
    final sourceExtension = playback.downloadAudioExtension;
    final outputExtension = playback.transcodeMp3 ? 'mp3' : sourceExtension;
    final direct = !playback.transcodeMp3 &&
        (sourceExtension == 'm4a' ||
            sourceExtension == 'mp3' ||
            sourceExtension == 'mp4' ||
            sourceExtension == 'webm' ||
            sourceExtension == 'ogg');
    final output = _outputFile(
      root,
      playback.video.title,
      outputExtension,
      id,
    );
    if (direct) {
      await _download(
        id,
        url,
        output,
        onProgress: (progress, received, total) {
          _put(
            _tasks[id]!.copyWith(
              status: DownloadStatus.downloading,
              progress: progress,
              receivedBytes: received,
              totalBytes: total,
              speedBytesPerSecond: _noteSpeed(id, received),
            ),
          );
        },
      );
    } else {
      final work = Directory('${root.path}${Platform.pathSeparator}.parts');
      await work.create(recursive: true);
      final part = File(
        '${work.path}${Platform.pathSeparator}$id.$sourceExtension',
      );
      await _download(
        id,
        url,
        part,
        onProgress: (progress, received, total) {
          _put(
            _tasks[id]!.copyWith(
              status: DownloadStatus.downloading,
              progress: progress * 0.85,
              receivedBytes: received,
              totalBytes: total,
              speedBytesPerSecond: _noteSpeed(id, received),
            ),
          );
        },
      );
      _throwIfStopped(id);
      await _encodeAudio(
        id: id,
        inputPath: part.path,
        outputPath: output.path,
        duration: playback.video.duration,
        mp3: playback.transcodeMp3,
        bitrateKbps: playback.audioBitrateKbps,
      );
      await _deleteQuietly(part);
    }
    _put(
      _tasks[id]!.copyWith(
        status: DownloadStatus.completed,
        progress: 1,
        outputPath: output.path,
      ),
      force: true,
    );
  }

  Future<void> _encodeAudio({
    required String id,
    required String inputPath,
    required String outputPath,
    required Duration? duration,
    bool mp3 = false,
    int bitrateKbps = 0,
  }) async {
    _put(
      _tasks[id]!.copyWith(status: DownloadStatus.muxing, progress: 0.9),
      force: true,
    );
    final done = Completer<void>();
    final rate = bitrateKbps > 0 ? bitrateKbps : 192;
    final args = mp3
        ? [
            '-y',
            '-i',
            inputPath,
            '-vn',
            '-c:a',
            'libmp3lame',
            '-b:a',
            '${rate}k',
            outputPath,
          ]
        : [
            '-y',
            '-i',
            inputPath,
            '-vn',
            '-c:a',
            'aac',
            '-b:a',
            '${rate}k',
            outputPath,
          ];
    final session = await FFmpegKit.executeWithArgumentsAsync(
      args,
      (session) async {
        final code = await session.getReturnCode();
        if (!done.isCompleted) {
          if (ReturnCode.isSuccess(code)) {
            done.complete();
          } else if (_canceled.contains(id)) {
            done.completeError(StateError('Download canceled'));
          } else {
            done.completeError(
              StateError(
                'Audio encode failed (${code?.getValue() ?? 'unknown'})',
              ),
            );
          }
        }
      },
      null,
      (Statistics stats) {
        final length = duration?.inMilliseconds ?? 0;
        if (length <= 0) return;
        final ratio = (stats.getTime() / length).clamp(0, 1).toDouble();
        final task = _tasks[id];
        if (task == null) return;
        _put(
          task.copyWith(
            status: DownloadStatus.muxing,
            progress: 0.9 + ratio * 0.1,
          ),
        );
      },
    );
    final sessionId = session.getSessionId();
    if (sessionId != null) _sessions[id] = sessionId;
    try {
      await done.future;
    } finally {
      _sessions.remove(id);
    }
  }

  static const _chunkBytes = 10 * 1024 * 1024;

  Future<void> _download(
    String id,
    Uri url,
    File file, {
    required void Function(double progress, int received, int total) onProgress,
  }) async {
    _throwIfStopped(id);
    final client = http.Client();
    _clients.putIfAbsent(id, () => []).add(client);
    IOSink? sink;
    try {
      final ranged = _supportsRanges(url);
      var offset = await file.exists() ? await file.length() : 0;
      var total = 0;
      var guard = 0;
      while (guard++ < 20000) {
        _throwIfStopped(id);
        final end = ranged ? offset + _chunkBytes - 1 : null;
        var response = await _openDownload(
          client,
          url,
          offset,
          end: ranged ? end : null,
        );
        if (response == null && offset > 0) {
          if (await file.exists()) await file.delete();
          offset = 0;
          response = await _openDownload(
            client,
            url,
            0,
            end: ranged ? _chunkBytes - 1 : null,
          );
        }
        if (response == null) {
          throw const HttpException('Download failed (403)');
        }
        if (response.statusCode == 416 && offset > 0) {
          onProgress(1, offset, offset);
          return;
        }
        final requested = end == null ? null : end - offset + 1;
        final rangeTotal = _contentRangeTotal(
          response.headers['content-range'],
        );
        final partial = response.statusCode == 206 || rangeTotal != null;
        if (!partial && offset > 0) {
          await response.stream.drain<void>();
          await sink?.close();
          sink = null;
          if (await file.exists()) await file.delete();
          offset = 0;
          continue;
        }
        sink ??= file.openWrite(
          mode: offset > 0 ? FileMode.append : FileMode.write,
        );
        final before = offset;
        await for (final chunk in response.stream) {
          _throwIfStopped(id);
          sink.add(chunk);
          offset += chunk.length;
          final known = rangeTotal ??
              (response.contentLength == null
                  ? 0
                  : (partial ? before : 0) + response.contentLength!);
          if (known > total) total = known;
          final progress = total <= 0
              ? 0.0
              : (offset / total).clamp(0, 1).toDouble();
          onProgress(progress, offset, total);
        }
        final received = offset - before;
        if (received <= 0) {
          throw const HttpException('Download stalled');
        }
        if (rangeTotal != null && offset >= rangeTotal) break;
        if (!ranged || requested == null) break;
        if (received < requested) break;
      }
      if (total > 0 && offset < total) {
        throw const HttpException('Download incomplete');
      }
      await sink?.flush();
      await sink?.close();
      sink = null;
      if (total <= 0) total = offset;
      onProgress(1, offset, total);
    } finally {
      _clients[id]?.remove(client);
      client.close();
      await sink?.close();
    }
  }

  bool _supportsRanges(Uri url) {
    final value = url.toString().toLowerCase();
    return !value.contains('.m3u8') && !value.contains('mpegurl');
  }

  int? _contentRangeTotal(String? header) {
    if (header == null) return null;
    final slash = header.lastIndexOf('/');
    if (slash < 0 || slash == header.length - 1) return null;
    final raw = header.substring(slash + 1).trim();
    if (raw == '*') return null;
    return int.tryParse(raw);
  }

  String? _muxDetail(String? logs) {
    if (logs == null || logs.trim().isEmpty) return null;
    final lines = logs
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    for (final line in lines.reversed) {
      final lower = line.toLowerCase();
      if (lower.contains('error') ||
          lower.contains('invalid') ||
          lower.contains('failed') ||
          lower.contains('matches no streams')) {
        return line.length > 140 ? line.substring(0, 140) : line;
      }
    }
    final last = lines.isEmpty ? null : lines.last;
    if (last == null) return null;
    return last.length > 140 ? last.substring(0, 140) : last;
  }

  Future<void> _mux({
    required String id,
    required String videoPath,
    required String audioPath,
    required String outputPath,
    required String extension,
    required Duration? duration,
  }) async {
    _put(
      _tasks[id]!.copyWith(status: DownloadStatus.muxing, progress: 0.9),
      force: true,
    );
    final args = <String>[
      '-y',
      '-i',
      videoPath,
      '-i',
      audioPath,
      '-c',
      'copy',
      '-map',
      '0:v:0',
      '-map',
      '1:a:0',
      if (extension == 'mp4') ...['-movflags', '+faststart'],
      outputPath,
    ];
    try {
      await _runMux(id, args, duration);
    } catch (error) {
      if (_canceled.contains(id) || _paused.contains(id)) rethrow;
      debugPrint('Mapped mux failed: $error');
      await _runMux(id, [
        '-y',
        '-i',
        videoPath,
        '-i',
        audioPath,
        '-c',
        'copy',
        if (extension == 'mp4') ...['-movflags', '+faststart'],
        outputPath,
      ], duration);
    }
  }

  Future<void> _runMux(
    String id,
    List<String> args,
    Duration? duration,
  ) async {
    final done = Completer<void>();
    final session = await FFmpegKit.executeWithArgumentsAsync(
      args,
      (session) async {
        final code = await session.getReturnCode();
        if (!done.isCompleted) {
          if (ReturnCode.isSuccess(code)) {
            done.complete();
          } else if (_canceled.contains(id)) {
            done.completeError(StateError('Download canceled'));
          } else {
            final logs = await session.getAllLogsAsString();
            final detail = _muxDetail(logs);
            debugPrint('Mux failed (${code?.getValue()}): $logs');
            done.completeError(
              StateError(
                detail == null
                    ? 'Mux failed (${code?.getValue() ?? 'unknown'})'
                    : 'Mux failed: $detail',
              ),
            );
          }
        }
      },
      null,
      (Statistics stats) {
        final length = duration?.inMilliseconds ?? 0;
        if (length <= 0) return;
        final ratio = (stats.getTime() / length).clamp(0, 1).toDouble();
        final task = _tasks[id];
        if (task == null) return;
        _put(
          task.copyWith(
            status: DownloadStatus.muxing,
            progress: 0.9 + ratio * 0.1,
          ),
        );
      },
    );
    final sessionId = session.getSessionId();
    if (sessionId != null) _sessions[id] = sessionId;
    try {
      await done.future;
    } finally {
      _sessions.remove(id);
    }
  }

  Future<http.StreamedResponse?> _openDownload(
    http.Client client,
    Uri url,
    int existing, {
    int? end,
  }) async {
    const profiles = <Map<String, String>>[
      {
        'User-Agent':
            'com.google.android.youtube/20.10.38 (Linux; U; Android 11) gzip',
        'Accept': '*/*',
        'Accept-Encoding': 'identity',
      },
      {
        'User-Agent':
            'com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X;)',
        'Accept': '*/*',
        'Accept-Encoding': 'identity',
      },
      {
        'User-Agent': AppConstants.webUserAgent,
        'Referer': '${AppConstants.youtubeOrigin}/',
        'Accept': '*/*',
        'Accept-Encoding': 'identity',
      },
    ];
    for (final headers in profiles) {
      final request = http.Request('GET', url)..headers.addAll(headers);
      if (end != null) {
        request.headers['Range'] = 'bytes=$existing-$end';
      } else if (existing > 0) {
        request.headers['Range'] = 'bytes=$existing-';
      }
      final response = await client.send(request);
      if (response.statusCode < 400 || response.statusCode == 416) {
        return response;
      }
      await response.stream.drain<void>();
    }
    return null;
  }

  Future<void> _prepareAccess() async {
    if (!Platform.isAndroid) return;
    await [
      Permission.notification,
      Permission.storage,
    ].request();
  }

  Future<Directory> _directory() async {
    final custom = _settings.downloadDirectory;
    if (custom != null && custom.isNotEmpty) {
      final dir = Directory(custom);
      if (await dir.exists()) return dir;
    }
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}${Platform.pathSeparator}Y-STREAM');
    await dir.create(recursive: true);
    return dir;
  }

  File _outputFile(Directory root, String title, String extension, String id) {
    final name = AppFormat.safeFileName(title);
    var file = File('${root.path}${Platform.pathSeparator}$name.$extension');
    if (file.existsSync()) {
      file = File('${root.path}${Platform.pathSeparator}$name-$id.$extension');
    }
    return file;
  }

  String _muxExtension(String videoExtension, String audioExtension) {
    final videoMp4 = videoExtension == 'mp4' || videoExtension == 'm4a';
    final audioMp4 = audioExtension == 'm4a' || audioExtension == 'mp4';
    if (videoMp4 && audioMp4) return 'mp4';
    return 'mkv';
  }

  int _noteSpeed(String id, int received) {
    final now = DateTime.now();
    final sample = _speeds[id];
    if (sample == null) {
      _speeds[id] = _SpeedSample(received, now, 0);
      return 0;
    }
    final elapsed = now.difference(sample.at).inMilliseconds;
    if (elapsed < 400) return sample.speed;
    final delta = received - sample.bytes;
    final speed = delta <= 0 ? 0 : (delta * 1000 / elapsed).round();
    _speeds[id] = _SpeedSample(received, now, speed);
    return speed;
  }

  void _throwIfStopped(String id) {
    if (_canceled.contains(id)) throw const _DownloadStop.canceled();
    if (_paused.contains(id)) throw const _DownloadStop.paused();
  }

  Future<void> _settleStop(String id, _DownloadStop stop) async {
    if (!stop.paused) return;
    final task = _tasks[id];
    if (task == null || task.status == DownloadStatus.completed) return;
    _put(
      task.copyWith(status: DownloadStatus.paused, speedBytesPerSecond: 0),
      force: true,
    );
  }

  bool _canPause(DownloadStatus status) {
    return status == DownloadStatus.queued ||
        status == DownloadStatus.downloading ||
        status == DownloadStatus.muxing;
  }

  void _closeClients(String id) {
    final clients = _clients.remove(id);
    if (clients == null) return;
    for (final client in clients) {
      client.close();
    }
  }

  bool _keepPart(String id) {
    if (_paused.contains(id) ||
        _clients.containsKey(id) ||
        _sessions.containsKey(id)) {
      return true;
    }
    final task = _tasks[id];
    if (task == null) return false;
    return _canPause(task.status) || task.status == DownloadStatus.paused;
  }

  Future<void> _rememberTasks() async {
    await _cache.writeDownloads(tasks);
  }

  Future<void> _pulse() async {
    try {
      await HapticFeedback.lightImpact();
    } catch (_) {}
  }

  void _put(DownloadTaskModel task, {bool force = false}) {
    final previous = _tasks[task.id];
    _tasks[task.id] = task;
    final finished =
        task.status == DownloadStatus.completed &&
        previous?.status != DownloadStatus.completed;
    if (finished) {
      _jobs.remove(task.id);
      unawaited(_pulse());
    }
    if (previous?.status != task.status) unawaited(_rememberTasks());
    final now = DateTime.now();
    final quiet =
        !force &&
        task.status == DownloadStatus.downloading &&
        now.difference(_lastNotify) < const Duration(milliseconds: 120);
    if (quiet) return;
    _lastNotify = now;
    update();
    unawaited(
      _systemNotify(task, force: finished || previous?.status != task.status),
    );
  }

  Future<void> _systemNotify(
    DownloadTaskModel task, {
    required bool force,
  }) async {
    if (!Platform.isAndroid) return;
    final now = DateTime.now();
    if (!force &&
        now.difference(_lastSystemNotify) < const Duration(milliseconds: 800)) {
      return;
    }
    _lastSystemNotify = now;
    final percent = (task.progress * 100).round();
    final bounded = percent < 0 ? 0 : (percent > 100 ? 100 : percent);
    try {
      await const MethodChannel(AppConstants.sessionChannel)
          .invokeMethod<void>('showDownload', {
            'id': task.id,
            'title': task.title,
            'progress': bounded,
            'status': task.status.name,
          });
    } catch (error) {
      debugPrint('Download notification skipped: $error');
    }
  }

  Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }
}

class _SpeedSample {
  const _SpeedSample(this.bytes, this.at, this.speed);

  final int bytes;
  final DateTime at;
  final int speed;
}
