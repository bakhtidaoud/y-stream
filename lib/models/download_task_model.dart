enum DownloadStatus {
  queued,
  downloading,
  muxing,
  paused,
  completed,
  failed,
  canceled,
}

class DownloadTaskModel {
  const DownloadTaskModel({
    required this.id,
    required this.videoId,
    required this.title,
    required this.author,
    this.thumbnailUrl = '',
    this.status = DownloadStatus.queued,
    this.progress = 0,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.outputPath,
    this.error,
    this.speedBytesPerSecond = 0,
  });

  final String id;
  final String videoId;
  final String title;
  final String author;
  final String thumbnailUrl;
  final DownloadStatus status;
  final double progress;
  final int receivedBytes;
  final int totalBytes;
  final String? outputPath;
  final String? error;
  final int speedBytesPerSecond;

  DownloadTaskModel copyWith({
    DownloadStatus? status,
    double? progress,
    int? receivedBytes,
    int? totalBytes,
    String? outputPath,
    String? error,
    int? speedBytesPerSecond,
  }) {
    return DownloadTaskModel(
      id: id,
      videoId: videoId,
      title: title,
      author: author,
      thumbnailUrl: thumbnailUrl,
      status: status ?? this.status,
      progress: progress ?? this.progress,
      receivedBytes: receivedBytes ?? this.receivedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      outputPath: outputPath ?? this.outputPath,
      error: error ?? this.error,
      speedBytesPerSecond: speedBytesPerSecond ?? this.speedBytesPerSecond,
    );
  }
}
