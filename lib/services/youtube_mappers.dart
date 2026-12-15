import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../models/channel_model.dart';
import '../models/playlist_model.dart';
import '../models/video_model.dart';

VideoModel mapVideo(Video video) {
  return VideoModel(
    id: video.id.value,
    title: video.title,
    author: video.author,
    channelId: video.channelId.value,
    description: video.description,
    thumbnailUrl: video.thumbnails.highResUrl,
    duration: video.duration,
    viewCount: video.engagement.viewCount,
    likeCount: video.engagement.likeCount,
    uploadDate: video.uploadDate,
    publishedLabel: video.uploadDateRaw ?? '',
    isLive: video.isLive,
    tags: video.keywords.toList(),
  );
}

ChannelModel mapChannel(Channel channel) {
  return ChannelModel(
    id: channel.id.value,
    title: channel.title,
    avatarUrl: channel.logoUrl,
    bannerUrl: channel.bannerUrl,
    subscriberCount: channel.subscribersCount,
  );
}

PlaylistModel mapPlaylist(Playlist playlist) {
  return PlaylistModel(
    id: playlist.id.value,
    title: playlist.title,
    author: playlist.author,
    description: playlist.description,
    thumbnailUrl: playlist.thumbnails.highResUrl,
    videoCount: playlist.videoCount,
  );
}
