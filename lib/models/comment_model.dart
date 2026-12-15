class CommentModel {
  const CommentModel({
    required this.author,
    required this.text,
    this.channelId = '',
    this.likeCount = 0,
    this.publishedTime = '',
    this.replyCount = 0,
    this.hearted = false,
    this.avatarUrl = '',
  });

  final String author;
  final String channelId;
  final String text;
  final int likeCount;
  final String publishedTime;
  final int replyCount;
  final bool hearted;
  final String avatarUrl;
}
