class VideoModel {
  const VideoModel({
    required this.id,
    required this.title,
    required this.author,
    required this.channelId,
    this.description = '',
    this.thumbnailUrl = '',
    this.channelAvatarUrl = '',
    this.duration,
    this.viewCount,
    this.likeCount,
    this.commentCount,
    this.uploadDate,
    this.publishedLabel = '',
    this.isLive = false,
    this.tags = const [],
    this.dislikeCount,
    this.localPath = '',
  });

  final String id;
  final String title;
  final String author;
  final String channelId;
  final String description;
  final String thumbnailUrl;
  final String channelAvatarUrl;
  final Duration? duration;
  final int? viewCount;
  final int? likeCount;
  final int? commentCount;
  final DateTime? uploadDate;
  final String publishedLabel;
  final bool isLive;
  final List<String> tags;
  final int? dislikeCount;
  final String localPath;

  String get watchUrl => 'https://www.youtube.com/watch?v=$id';

  VideoModel copyWith({
    int? dislikeCount,
    int? commentCount,
    String? localPath,
  }) {
    return VideoModel(
      id: id,
      title: title,
      author: author,
      channelId: channelId,
      description: description,
      thumbnailUrl: thumbnailUrl,
      channelAvatarUrl: channelAvatarUrl,
      duration: duration,
      viewCount: viewCount,
      likeCount: likeCount,
      commentCount: commentCount ?? this.commentCount,
      uploadDate: uploadDate,
      publishedLabel: publishedLabel,
      isLive: isLive,
      tags: tags,
      dislikeCount: dislikeCount ?? this.dislikeCount,
      localPath: localPath ?? this.localPath,
    );
  }
}

class QualityOption {
  const QualityOption({
    required this.label,
    required this.url,
    required this.includesAudio,
    this.height = 0,
    this.fileExtension = 'mp4',
    this.detail = '',
    this.audioOnly = false,
    this.transcodeMp3 = false,
    this.bitrateKbps = 0,
  });

  final String label;
  final Uri url;
  final bool includesAudio;
  final int height;
  final String fileExtension;
  final String detail;
  final bool audioOnly;
  final bool transcodeMp3;
  final int bitrateKbps;
}

class CaptionTrack {
  const CaptionTrack({required this.code, required this.name});

  final String code;
  final String name;
}

class CaptionCue {
  const CaptionCue({
    required this.start,
    required this.end,
    required this.text,
  });

  final Duration start;
  final Duration end;
  final String text;
}
