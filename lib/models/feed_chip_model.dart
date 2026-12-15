class FeedChipModel {
  const FeedChipModel({
    required this.id,
    required this.label,
    this.query,
    this.live = false,
    this.params,
    this.continuationToken,
  });

  final String id;
  final String label;
  final String? query;
  final bool live;
  final String? params;
  final String? continuationToken;
}
