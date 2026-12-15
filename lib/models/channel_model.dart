class ChannelModel {
  const ChannelModel({
    required this.id,
    required this.title,
    this.handle = '',
    this.avatarUrl = '',
    this.bannerUrl = '',
    this.subscriberCount,
    this.description = '',
  });

  final String id;
  final String title;
  final String handle;
  final String avatarUrl;
  final String bannerUrl;
  final int? subscriberCount;
  final String description;

  ChannelModel copyWith({
    String? handle,
    String? description,
    String? bannerUrl,
  }) {
    return ChannelModel(
      id: id,
      title: title,
      handle: handle ?? this.handle,
      avatarUrl: avatarUrl,
      bannerUrl: bannerUrl ?? this.bannerUrl,
      subscriberCount: subscriberCount,
      description: description ?? this.description,
    );
  }
}
