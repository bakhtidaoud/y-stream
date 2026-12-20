final _videoId = RegExp(r'^[A-Za-z0-9_-]{11}$');
final _sharedUrl = RegExp(
  r'(?:https?://)?(?:www\.|m\.|music\.)?(?:youtube\.com|youtu\.be)/[^\s]+',
  caseSensitive: false,
);

/// A video or playlist found in a shared or opened YouTube link.
class SharedYoutubeTarget {
  const SharedYoutubeTarget({this.videoId, this.playlistId});

  final String? videoId;
  final String? playlistId;
}

/// Reads the first YouTube video or playlist from shared text or a URL.
SharedYoutubeTarget? parseSharedYoutube(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;
  for (final match in _sharedUrl.allMatches(text)) {
    final rawUrl = match.group(0)!.replaceAll(RegExp(r'[),.;]+$'), '');
    final target = _parseUrl(rawUrl);
    if (target != null) return target;
  }
  return null;
}

SharedYoutubeTarget? _parseUrl(String raw) {
  final value = raw.startsWith('http') ? raw : 'https://$raw';
  final uri = Uri.tryParse(value);
  if (uri == null) return null;
  final host = uri.host.toLowerCase();
  final youtube =
      host == 'youtu.be' ||
      host.endsWith('.youtu.be') ||
      host.endsWith('youtube.com');
  if (!youtube) return null;

  String? videoId;
  if (host == 'youtu.be' || host.endsWith('.youtu.be')) {
    final segment = uri.pathSegments.isEmpty ? '' : uri.pathSegments.first;
    if (_videoId.hasMatch(segment)) videoId = segment;
  } else {
    final queryId = uri.queryParameters['v'];
    if (queryId != null && _videoId.hasMatch(queryId)) videoId = queryId;
    if (videoId == null) {
      final parts = uri.pathSegments;
      for (var index = 0; index < parts.length - 1; index++) {
        final head = parts[index].toLowerCase();
        final next = parts[index + 1];
        final known =
            head == 'shorts' ||
            head == 'embed' ||
            head == 'live' ||
            head == 'v' ||
            head == 'e';
        if (known && _videoId.hasMatch(next)) {
          videoId = next;
          break;
        }
      }
    }
  }

  final list = uri.queryParameters['list'];
  final playlistId = list == null || list.isEmpty ? null : list;
  if (videoId == null && playlistId == null) return null;
  return SharedYoutubeTarget(videoId: videoId, playlistId: playlistId);
}
