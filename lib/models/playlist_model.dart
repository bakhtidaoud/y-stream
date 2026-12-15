class PlaylistModel {
  const PlaylistModel({
    required this.id,
    required this.title,
    this.author = '',
    this.description = '',
    this.thumbnailUrl = '',
    this.videoCount,
  });

  final String id;
  final String title;
  final String author;
  final String description;
  final String thumbnailUrl;
  final int? videoCount;
}
