import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../models/channel_model.dart';
import '../models/download_task_model.dart';
import '../models/playlist_model.dart';
import '../models/short_video_model.dart';
import '../models/user_library_model.dart';
import '../models/video_model.dart';

class CachedHome {
  const CachedHome({required this.videos, required this.shorts});

  final List<VideoModel> videos;
  final List<ShortVideoModel> shorts;
}

class BrowseCache {
  Future<void> _chain = Future<void>.value();
  Map<String, dynamic> _data = {};
  var _loaded = false;

  Future<CachedHome?> readHome() {
    return _sync(() async {
      await _load();
      final home = _data['home'];
      if (home is! Map) return null;
      final videos = _videos(home['videos']);
      if (videos.isEmpty) return null;
      return CachedHome(videos: videos, shorts: _shorts(home['shorts']));
    });
  }

  Future<void> writeHome(
    List<VideoModel> videos,
    List<ShortVideoModel> shorts,
  ) {
    return _update((data) {
      data['home'] = {
        'videos': [for (final video in videos.take(24)) _videoJson(video)],
        'shorts': [for (final short in shorts.take(12)) _shortJson(short)],
      };
    });
  }

  Future<UserLibrary?> readLibrary() {
    return _sync(() async {
      await _load();
      final library = _data['library'];
      if (library is! Map) return null;
      final history = _videos(library['history']);
      final subscriptions = _channels(library['subscriptions']);
      final playlists = _playlists(library['playlists']);
      if (history.isEmpty && subscriptions.isEmpty && playlists.isEmpty) {
        return null;
      }
      return UserLibrary(
        history: history,
        watchLater: _playlist(library['watchLater']),
        likedVideos: _playlist(library['likedVideos']),
        subscriptions: subscriptions,
        playlists: playlists,
      );
    });
  }

  Future<void> writeLibrary(UserLibrary library) {
    return _update((data) {
      data['library'] = {
        'history': [
          for (final video in library.history.take(30)) _videoJson(video),
        ],
        'watchLater': _playlistJson(library.watchLater),
        'likedVideos': _playlistJson(library.likedVideos),
        'subscriptions': [
          for (final channel in library.subscriptions.take(40))
            _channelJson(channel),
        ],
        'playlists': [
          for (final playlist in library.playlists.take(40))
            _playlistJson(playlist),
        ],
      };
    });
  }

  Future<List<DownloadTaskModel>> readDownloads() {
    return _sync(() async {
      await _load();
      final items = _data['downloads'];
      if (items is! List) return const [];
      final tasks = <DownloadTaskModel>[];
      for (final item in items) {
        if (item is! Map) continue;
        final task = _download(item);
        if (task != null) tasks.add(task);
      }
      return tasks;
    });
  }

  Future<void> writeDownloads(List<DownloadTaskModel> tasks) {
    return _update((data) {
      data['downloads'] = [
        for (final task in tasks)
          if (task.status != DownloadStatus.canceled) _downloadJson(task),
      ];
    });
  }

  Future<void> _load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final file = await _file();
      if (file != null && await file.exists()) {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map) _data = Map<String, dynamic>.from(decoded);
      }
    } catch (error) {
      debugPrint('Cache read skipped: $error');
    }
  }

  Future<void> _update(void Function(Map<String, dynamic> data) change) {
    return _sync(() async {
      await _load();
      change(_data);
      try {
        final file = await _file();
        if (file == null) return;
        await file.parent.create(recursive: true);
        await file.writeAsString(jsonEncode(_data));
      } catch (error) {
        debugPrint('Cache write skipped: $error');
      }
    });
  }

  Future<T> _sync<T>(Future<T> Function() action) {
    final run = _chain.then((_) => action());
    _chain = run.then((_) {}, onError: (_) {});
    return run;
  }

  Future<File?> _file() async {
    try {
      final dir = await getApplicationSupportDirectory();
      return File('${dir.path}${Platform.pathSeparator}ystream-cache.json');
    } catch (error) {
      debugPrint('Cache folder unavailable: $error');
      return null;
    }
  }
}

Map<String, dynamic> _videoJson(VideoModel video) {
  return {
    'id': video.id,
    'title': video.title,
    'author': video.author,
    'channelId': video.channelId,
    'thumbnailUrl': video.thumbnailUrl,
    'channelAvatarUrl': video.channelAvatarUrl,
    'publishedLabel': video.publishedLabel,
    'viewCount': video.viewCount,
    'durationMs': video.duration?.inMilliseconds,
    'isLive': video.isLive,
  };
}

VideoModel? _video(Object? raw) {
  if (raw is! Map) return null;
  final id = raw['id'];
  final title = raw['title'];
  if (id is! String || title is! String || id.isEmpty) return null;
  final durationMs = raw['durationMs'];
  final views = raw['viewCount'];
  return VideoModel(
    id: id,
    title: title,
    author: raw['author'] is String ? raw['author'] as String : '',
    channelId: raw['channelId'] is String ? raw['channelId'] as String : '',
    thumbnailUrl: raw['thumbnailUrl'] is String
        ? raw['thumbnailUrl'] as String
        : '',
    channelAvatarUrl: raw['channelAvatarUrl'] is String
        ? raw['channelAvatarUrl'] as String
        : '',
    publishedLabel: raw['publishedLabel'] is String
        ? raw['publishedLabel'] as String
        : '',
    viewCount: views is int ? views : null,
    duration: durationMs is int ? Duration(milliseconds: durationMs) : null,
    isLive: raw['isLive'] == true,
  );
}

List<VideoModel> _videos(Object? raw) {
  if (raw is! List) return const [];
  return [for (final item in raw) _video(item)]
      .whereType<VideoModel>()
      .toList();
}

Map<String, dynamic> _shortJson(ShortVideoModel short) {
  return {
    'id': short.id,
    'title': short.title,
    'author': short.author,
    'channelId': short.channelId,
    'thumbnailUrl': short.thumbnailUrl,
    'viewCountLabel': short.viewCountLabel,
  };
}

List<ShortVideoModel> _shorts(Object? raw) {
  if (raw is! List) return const [];
  final shorts = <ShortVideoModel>[];
  for (final item in raw) {
    if (item is! Map) continue;
    final id = item['id'];
    final title = item['title'];
    if (id is! String || title is! String || id.isEmpty) continue;
    shorts.add(
      ShortVideoModel(
        id: id,
        title: title,
        author: item['author'] is String ? item['author'] as String : '',
        channelId: item['channelId'] is String
            ? item['channelId'] as String
            : '',
        thumbnailUrl: item['thumbnailUrl'] is String
            ? item['thumbnailUrl'] as String
            : '',
        viewCountLabel: item['viewCountLabel'] is String
            ? item['viewCountLabel'] as String
            : '',
      ),
    );
  }
  return shorts;
}

Map<String, dynamic> _channelJson(ChannelModel channel) {
  return {
    'id': channel.id,
    'title': channel.title,
    'handle': channel.handle,
    'avatarUrl': channel.avatarUrl,
  };
}

List<ChannelModel> _channels(Object? raw) {
  if (raw is! List) return const [];
  final channels = <ChannelModel>[];
  for (final item in raw) {
    if (item is! Map) continue;
    final id = item['id'];
    final title = item['title'];
    if (id is! String || title is! String || id.isEmpty) continue;
    channels.add(
      ChannelModel(
        id: id,
        title: title,
        handle: item['handle'] is String ? item['handle'] as String : '',
        avatarUrl: item['avatarUrl'] is String
            ? item['avatarUrl'] as String
            : '',
      ),
    );
  }
  return channels;
}

Map<String, dynamic>? _playlistJson(PlaylistModel? playlist) {
  if (playlist == null) return null;
  return {
    'id': playlist.id,
    'title': playlist.title,
    'author': playlist.author,
    'thumbnailUrl': playlist.thumbnailUrl,
    'videoCount': playlist.videoCount,
  };
}

PlaylistModel? _playlist(Object? raw) {
  if (raw is! Map) return null;
  final id = raw['id'];
  final title = raw['title'];
  if (id is! String || title is! String || id.isEmpty) return null;
  final count = raw['videoCount'];
  return PlaylistModel(
    id: id,
    title: title,
    author: raw['author'] is String ? raw['author'] as String : '',
    thumbnailUrl: raw['thumbnailUrl'] is String
        ? raw['thumbnailUrl'] as String
        : '',
    videoCount: count is int ? count : null,
  );
}

List<PlaylistModel> _playlists(Object? raw) {
  if (raw is! List) return const [];
  return [for (final item in raw) _playlist(item)]
      .whereType<PlaylistModel>()
      .toList();
}

Map<String, dynamic> _downloadJson(DownloadTaskModel task) {
  return {
    'id': task.id,
    'videoId': task.videoId,
    'title': task.title,
    'author': task.author,
    'thumbnailUrl': task.thumbnailUrl,
    'outputPath': task.outputPath,
    'status': task.status.name,
    'progress': task.progress,
    'error': task.error,
  };
}

DownloadTaskModel? _download(Map raw) {
  final id = raw['id'];
  final videoId = raw['videoId'];
  final title = raw['title'];
  if (id is! String || videoId is! String || title is! String) return null;
  return DownloadTaskModel(
    id: id,
    videoId: videoId,
    title: title,
    author: raw['author'] is String ? raw['author'] as String : '',
    thumbnailUrl: raw['thumbnailUrl'] is String
        ? raw['thumbnailUrl'] as String
        : '',
    status: _downloadStatus(raw['status']),
    progress: raw['progress'] is num ? (raw['progress'] as num).toDouble() : 1,
    outputPath: raw['outputPath'] is String
        ? raw['outputPath'] as String
        : null,
    error: raw['error'] is String ? raw['error'] as String : null,
  );
}

DownloadStatus _downloadStatus(Object? raw) {
  if (raw is! String) return DownloadStatus.completed;
  for (final status in DownloadStatus.values) {
    if (status.name == raw) return status;
  }
  return DownloadStatus.completed;
}
