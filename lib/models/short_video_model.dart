import 'video_model.dart';

class ShortVideoModel {
  const ShortVideoModel({
    required this.id,
    required this.title,
    required this.author,
    required this.channelId,
    this.thumbnailUrl = '',
    this.viewCountLabel = '',
  });

  final String id;
  final String title;
  final String author;
  final String channelId;
  final String thumbnailUrl;
  final String viewCountLabel;

  factory ShortVideoModel.fromVideo(VideoModel video) {
    return ShortVideoModel(
      id: video.id,
      title: video.title,
      author: video.author,
      channelId: video.channelId,
      thumbnailUrl: video.thumbnailUrl,
      viewCountLabel: video.publishedLabel,
    );
  }

  VideoModel toVideo() {
    return VideoModel(
      id: id,
      title: title,
      author: author,
      channelId: channelId,
      thumbnailUrl: thumbnailUrl,
      publishedLabel: viewCountLabel,
    );
  }
}
