import 'channel_model.dart';
import 'playlist_model.dart';
import 'video_model.dart';

/// Signed-in library sections from InnerTube `FElibrary`.
class UserLibrary {
  const UserLibrary({
    this.history = const [],
    this.watchLater,
    this.likedVideos,
    this.subscriptions = const [],
    this.playlists = const [],
  });

  final List<VideoModel> history;
  final PlaylistModel? watchLater;
  final PlaylistModel? likedVideos;
  final List<ChannelModel> subscriptions;
  final List<PlaylistModel> playlists;

  static const empty = UserLibrary();
}
