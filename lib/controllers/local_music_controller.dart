import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

import '../core/constants.dart';
import '../core/getx.dart';
import '../models/video_model.dart';
import '../services/settings_service.dart';

/// Loads songs stored on the device and keeps the local library searchable.
class LocalMusicController extends GetxController {
  LocalMusicController(this._settings);

  final SettingsService _settings;

  List<VideoModel> tracks = const [];
  var loading = false;
  var loaded = false;
  String? error;
  String query = '';

  List<VideoModel> get visible {
    final needle = query.trim().toLowerCase();
    if (needle.isEmpty) return tracks;
    return [
      for (final track in tracks)
        if (track.title.toLowerCase().contains(needle) ||
            track.author.toLowerCase().contains(needle))
          track,
    ];
  }

  void setQuery(String value) {
    query = value;
    update();
  }

  Future<void> load() async {
    loading = true;
    error = null;
    update();
    try {
      final allowed = await _requestAccess();
      if (!allowed) {
        tracks = const [];
        error = 'Allow music access to see songs on this device.';
        return;
      }
      final found = <String, VideoModel>{};
      for (final track in await _fromMediaStore()) {
        found[_key(track)] = track;
      }
      for (final track in await _fromDownloads()) {
        found.putIfAbsent(_key(track), () => track);
      }
      for (final track in await _fromPublicFolders()) {
        found.putIfAbsent(_key(track), () => track);
      }
      final next = found.values.toList()
        ..sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
      tracks = next;
      loaded = true;
      if (tracks.isEmpty) {
        error = 'No songs found on this device.';
      }
    } catch (failure) {
      error = AppFormat.friendlyError(failure);
    } finally {
      loading = false;
      update();
    }
  }

  Future<void> addFiles() async {
    final picked = await FilePicker.pickFiles(type: FileType.audio);
    if (picked.isEmpty) return;
    final extra = <VideoModel>[
      for (final file in picked)
        if (_pickedPath(file) != null)
          _fromPath(_pickedPath(file)!, title: file.name),
    ];
    if (extra.isEmpty) return;
    final found = <String, VideoModel>{
      for (final track in tracks) _key(track): track,
    };
    for (final track in extra) {
      found[_key(track)] = track;
    }
    tracks = found.values.toList()
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    error = null;
    loaded = true;
    update();
  }

  Future<bool> _requestAccess() async {
    if (!Platform.isAndroid) return true;
    final audio = await Permission.audio.request();
    if (audio.isGranted || audio.isLimited) return true;
    final storage = await Permission.storage.request();
    return storage.isGranted || storage.isLimited;
  }

  Future<List<VideoModel>> _fromMediaStore() async {
    if (!Platform.isAndroid) return const [];
    final raw = await const MethodChannel(
      AppConstants.sessionChannel,
    ).invokeMethod<List<dynamic>>('listLocalAudio');
    if (raw == null) return const [];
    final tracks = <VideoModel>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final map = item.map((key, value) => MapEntry(key.toString(), value));
      final path = map['path']?.toString() ?? '';
      final uri = map['uri']?.toString() ?? map['id']?.toString() ?? '';
      final playable = uri.isNotEmpty ? uri : path;
      if (playable.isEmpty) continue;
      final durationMs = map['durationMs'];
      tracks.add(
        VideoModel(
          id: playable,
          title: map['title']?.toString() ?? 'Track',
          author: map['artist']?.toString() ?? 'On this device',
          channelId: '',
          localPath: playable,
          duration: durationMs is num && durationMs > 0
              ? Duration(milliseconds: durationMs.round())
              : null,
        ),
      );
    }
    return tracks;
  }

  Future<List<VideoModel>> _fromDownloads() async {
    final root = await _downloadDirectory();
    if (!await root.exists()) return const [];
    final tracks = <VideoModel>[];
    await _collectAudio(root, tracks);
    return tracks;
  }

  Future<List<VideoModel>> _fromPublicFolders() async {
    if (!Platform.isAndroid) return const [];
    final tracks = <VideoModel>[];
    const folders = [
      '/storage/emulated/0/Music',
      '/storage/emulated/0/Download',
      '/storage/emulated/0/Downloads',
      '/storage/emulated/0/Documents',
      '/sdcard/Music',
      '/sdcard/Download',
    ];
    for (final path in folders) {
      final dir = Directory(path);
      if (!await dir.exists()) continue;
      await _collectAudio(dir, tracks);
    }
    return tracks;
  }

  Future<void> _collectAudio(Directory root, List<VideoModel> tracks) async {
    try {
      await for (final entity in root.list(recursive: true, followLinks: false)) {
        if (entity is! File) continue;
        if (!AppFormat.isLocalAudioPath(entity.path)) continue;
        tracks.add(_fromPath(entity.path));
      }
    } catch (error) {
      debugPrint('Local folder scan skipped: $error');
    }
  }

  Future<Directory> _downloadDirectory() async {
    final custom = _settings.downloadDirectory;
    if (custom != null && custom.isNotEmpty) {
      final dir = Directory(custom);
      if (await dir.exists()) return dir;
    }
    final docs = await getApplicationDocumentsDirectory();
    return Directory('${docs.path}${Platform.pathSeparator}Y-STREAM');
  }

  String? _pickedPath(PlatformFile file) {
    final path = file.path;
    if (path != null && path.isNotEmpty) return path;
    if (file.uri.scheme == 'content' || file.uri.scheme == 'file') {
      return file.uri.toString();
    }
    return null;
  }

  VideoModel _fromPath(String path, {String? title}) {
    final name = title ?? path.replaceAll('\\', '/').split('/').last;
    final dot = name.lastIndexOf('.');
    final label = dot > 0 ? name.substring(0, dot) : name;
    return VideoModel(
      id: path,
      title: label.isEmpty ? 'Track' : label,
      author: 'On this device',
      channelId: '',
      localPath: path,
    );
  }

  String _key(VideoModel track) {
    final path = track.localPath;
    if (path.startsWith('content:')) return path;
    return File(path).absolute.path.toLowerCase();
  }
}
