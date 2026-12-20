import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../core/constants.dart';
import '../core/crypto_utils.dart';
import '../models/channel_model.dart';
import '../models/comment_model.dart';
import '../models/feed_chip_model.dart';
import '../models/playlist_model.dart';
import '../models/short_video_model.dart';
import '../models/user_library_model.dart';
import '../models/user_profile_model.dart';
import '../models/video_model.dart';
import 'auth_service.dart';
import 'youtube_mappers.dart';

class InnertubePage {
  const InnertubePage({
    required this.videos,
    required this.shorts,
    this.continuation,
    this.title = '',
    this.searchQuery,
  });

  final List<VideoModel> videos;
  final List<ShortVideoModel> shorts;
  final String? continuation;
  final String title;

  /// When set, [continuation] belongs to search rather than browse.
  final String? searchQuery;
}

class InnertubeSearchPage {
  const InnertubeSearchPage({
    required this.videos,
    required this.shorts,
    required this.channels,
    required this.playlists,
    this.continuation,
  });

  final List<VideoModel> videos;
  final List<VideoModel> shorts;
  final List<ChannelModel> channels;
  final List<PlaylistModel> playlists;
  final String? continuation;
}

class HomeFeed {
  const HomeFeed({
    required this.videos,
    this.shorts = const [],
    this.chips = const [],
    this.continuation,
  });

  final List<VideoModel> videos;
  final List<ShortVideoModel> shorts;
  final List<FeedChipModel> chips;
  final String? continuation;
}

/// Signed requests against YouTube's web Innertube endpoints.
class InnertubeApiService {
  InnertubeApiService(
    this._session, {
    http.Client? client,
    this._youtube,
    this._language,
  }) : _client = client ?? http.Client();

  final SessionSnapshot Function() _session;
  final String Function()? _language;
  final http.Client _client;
  final YoutubeExplode? _youtube;
  UserProfileModel? _memoryProfile;
  VideoSearchList? _guestPage;
  String _clientVersion = AppConstants.innertubeClientVersion;
  String? _visitorData;
  Future<void>? _versionLoad;
  final Map<String, VideoModel> _cardStats = {};
  static const _guestPageToken = 'ystream.guest.next';

  Future<InnertubePage> home() async {
    final feed = await fetchHomeFeed();
    return InnertubePage(
      videos: feed.videos,
      shorts: const [],
      continuation: feed.continuation,
    );
  }

  /// Home recommendations. Signed-in sessions use `FEwhat_to_watch`.
  /// Logged-out sessions fall back to youtube_explode_dart search.
  Future<HomeFeed> fetchHomeFeed({
    String? continuationToken,
    String? params,
  }) async {
    if (continuationToken == _guestPageToken) return _guestHome(more: true);
    if (!_session().signedIn) return _guestHome();
    try {
      final data = await _post('browse', {
        if (continuationToken == null) 'browseId': 'FEwhat_to_watch',
        'continuation': ?continuationToken,
        'params': ?params,
      });
      final page = _pageFrom(data);
      var chips = continuationToken == null && params == null
          ? _chipsFrom(data)
          : const <FeedChipModel>[];
      if (chips.isEmpty && continuationToken == null && params == null) {
        chips = await _accountChipsFromHomePage();
      }
      if (page.videos.isEmpty && continuationToken == null && params == null) {
        final guest = await _guestHome();
        return HomeFeed(
          videos: guest.videos,
          shorts: page.shorts,
          chips: chips,
          continuation: guest.continuation,
        );
      }
      return HomeFeed(
        videos: page.videos,
        shorts: page.shorts,
        chips: chips,
        continuation: page.continuation,
      );
    } catch (error) {
      debugPrint('Home feed unavailable: $error');
      if (continuationToken != null || params != null) rethrow;
      final chips = await _accountChipsFromHomePage();
      final guest = await _guestHome();
      return HomeFeed(
        videos: guest.videos,
        shorts: guest.shorts,
        chips: chips,
        continuation: guest.continuation,
      );
    }
  }

  Future<void> rateVideo(String videoId, VideoRating rating) async {
    if (!_session().signedIn) {
      throw StateError('Sign in to rate this video.');
    }
    final endpoint = switch (rating) {
      VideoRating.liked => 'like/like',
      VideoRating.disliked => 'like/dislike',
      VideoRating.none => 'like/removelike',
    };
    await _post(endpoint, {
      'target': {'videoId': videoId},
    });
  }

  Future<ChannelBrowse> channelBrowse(String channelId) async {
    try {
      final data = await _post('browse', {'browseId': channelId});
      var parsed = _channelBrowse(data);
      if (parsed.videos.isEmpty) {
        final params = _tabParams(data, const ['video']);
        if (params != null) {
          final again = await _post('browse', {
            'browseId': channelId,
            'params': params,
          });
          final page = _pageFrom(again);
          parsed = ChannelBrowse(
            handle: parsed.handle,
            subscribed: parsed.subscribed,
            title: parsed.title,
            avatarUrl: parsed.avatarUrl,
            videos: page.videos,
            shorts: page.shorts,
          );
        }
      }
      return parsed;
    } catch (error) {
      debugPrint('Channel browse unavailable: $error');
      return const ChannelBrowse();
    }
  }

  Future<List<PlaylistModel>> channelPlaylists(String channelId) async {
    Map<String, dynamic> data;
    try {
      final home = await _post('browse', {'browseId': channelId});
      final params =
          _tabParams(home, const ['playlist']) ?? 'EglwbGF5bGlzdHPyBgQKAkIA';
      data = await _post('browse', {'browseId': channelId, 'params': params});
    } catch (error) {
      debugPrint('Channel playlists unavailable: $error');
      data = await _post('browse', {
        'browseId': channelId,
        'params': 'EglwbGF5bGlzdHPyBgQKAkIA',
      });
    }
    final playlists = <PlaylistModel>[];
    final seen = <String>{};
    _walk(data, (key, node) {
      if (!_isPlaylistKey(key) || playlists.length >= 40) {
        return;
      }
      final playlist = _playlist(node);
      if (playlist != null && seen.add(playlist.id)) playlists.add(playlist);
    });
    return playlists;
  }

  Future<void> setChannelSubscription(
    String channelId, {
    required bool subscribe,
  }) async {
    if (!_session().signedIn) {
      throw StateError('Sign in to subscribe.');
    }
    await _post(
      subscribe ? 'subscription/subscribe' : 'subscription/unsubscribe',
      {
        'channelIds': [channelId],
      },
    );
  }

  Future<void> addToWatchLater(String videoId) async {
    if (!_session().signedIn) {
      throw StateError('Sign in to use Watch Later.');
    }
    await _post('browse/edit_playlist', {
      'playlistId': 'WL',
      'actions': [
        {'action': 'ACTION_ADD_VIDEO', 'addedVideoId': videoId},
      ],
    });
  }

  /// History, Watch Later, Liked videos, subscriptions, and user playlists.
  Future<UserLibrary> fetchUserLibrary() async {
    if (!_session().signedIn) return UserLibrary.empty;
    var library = UserLibrary.empty;
    Map<String, dynamic>? libraryPage;
    try {
      libraryPage = await _post('browse', {'browseId': 'FElibrary'});
      library = _libraryFrom(libraryPage);
    } catch (error) {
      debugPrint('Library unavailable: $error');
    }
    if (library.playlists.isEmpty && libraryPage != null) {
      final params = _tabParams(libraryPage, const ['playlist']);
      if (params != null) {
        try {
          final again = await _post('browse', {
            'browseId': 'FElibrary',
            'params': params,
          });
          library = _mergeLibrary(library, _libraryFrom(again));
        } catch (error) {
          debugPrint('Playlist tab unavailable: $error');
        }
      }
    }
    if (library.playlists.isEmpty || library.subscriptions.isEmpty) {
      try {
        final guide = await _post('guide', const {});
        library = _mergeGuide(library, guide);
      } catch (error) {
        debugPrint('Guide unavailable: $error');
      }
    }
    if (library.history.isEmpty) {
      try {
        final page = _pageFrom(
          await _post('browse', {'browseId': 'FEhistory'}),
        );
        if (page.videos.isNotEmpty) {
          library = _withLibrary(library, history: page.videos);
        }
      } catch (error) {
        debugPrint('History unavailable: $error');
      }
    }
    if (library.subscriptions.isEmpty) {
      try {
        final channels = _channelsFrom(
          await _post('browse', {'browseId': 'FEchannels'}),
        );
        if (channels.isNotEmpty) {
          library = _withLibrary(library, subscriptions: channels);
        }
      } catch (error) {
        debugPrint('Subscriptions unavailable: $error');
      }
    }
    return library;
  }

  Future<InnertubePage> shortsFeed({String? continuation}) async {
    const queries = ['#shorts', 'shorts'];
    if (continuation != null && continuation.isNotEmpty) {
      for (final query in queries) {
        try {
          final page = await _shortsFromSearch(query, continuation: continuation);
          if (page != null) return page;
        } catch (error) {
          debugPrint('Shorts page skipped: $error');
        }
      }
    }
    for (final query in queries) {
      try {
        final page = await _shortsFromSearch(query);
        if (page != null) return page;
      } catch (error) {
        debugPrint('Shorts search skipped: $error');
      }
    }
    final exploded = await _explodeShorts();
    return InnertubePage(videos: const [], shorts: exploded);
  }

  Future<InnertubePage?> _shortsFromSearch(
    String query, {
    String? continuation,
  }) async {
    final found = await search(query: query, continuation: continuation);
    final videos = found.shorts.isNotEmpty ? found.shorts : found.videos;
    if (videos.isEmpty) return null;
    return InnertubePage(
      videos: const [],
      shorts: [for (final video in videos) ShortVideoModel.fromVideo(video)],
      continuation: found.continuation,
      searchQuery: query,
    );
  }

  Future<List<ShortVideoModel>> _explodeShorts() async {
    final youtube = _youtube;
    if (youtube == null) return const [];
    try {
      final results = await youtube.search.search('#shorts');
      return [
        for (final video in results.take(24))
          ShortVideoModel.fromVideo(mapVideo(video)),
      ];
    } catch (error) {
      debugPrint('Shorts lookup skipped: $error');
      return const [];
    }
  }

  Future<InnertubeSearchPage> search({
    required String query,
    String? params,
    String? continuation,
  }) async {
    final data = await _post('search', {
      if (continuation == null) 'query': query,
      'params': ?params,
      'continuation': ?continuation,
    });
    return _searchFrom(data);
  }

  Future<InnertubePage> browse({
    String browseId = 'FEwhat_to_watch',
    String? continuation,
  }) async {
    final data = await _post('browse', {
      if (continuation == null) 'browseId': browseId,
      'continuation': ?continuation,
    });
    return _pageFrom(data);
  }

  Future<VideoModel> cardStats(VideoModel video) async {
    final cached = _cardStats[video.id];
    if (cached != null) return cached;
    var likes = video.likeCount;
    var comments = video.commentCount;
    var duration = video.duration;
    try {
      final data = await _post('next', {'videoId': video.id});
      likes ??= _buttonCount(data, const [
        'likeButtonViewModel',
        'segmentedLikeDislikeButtonViewModel',
      ]);
      likes ??= _labeledCount(data, const ['like', "j'aime", 'jaime']);
      comments ??= _commentCountFrom(data);
      comments ??= _labeledCount(data, const ['comment']);
      duration ??= _durationOf(data);
    } catch (error) {
      debugPrint('Card stats skipped: $error');
    }
    final filled = VideoModel(
      id: video.id,
      title: video.title,
      author: video.author,
      channelId: video.channelId,
      description: video.description,
      thumbnailUrl: video.thumbnailUrl,
      channelAvatarUrl: video.channelAvatarUrl,
      duration: duration,
      viewCount: video.viewCount,
      likeCount: likes,
      commentCount: comments,
      uploadDate: video.uploadDate,
      publishedLabel: video.publishedLabel,
      isLive: video.isLive,
      tags: video.tags,
      dislikeCount: video.dislikeCount,
      localPath: video.localPath,
    );
    _cardStats[video.id] = filled;
    return filled;
  }

  int? _buttonCount(Map<String, dynamic> data, List<String> keys) {
    for (final key in keys) {
      final node = _findNamed(data, key);
      if (node == null) continue;
      final text =
          _text(node['title']) ??
          _text(node['likeCount']) ??
          _text(node['defaultText']);
      if (text == null) continue;
      final count = AppFormat.parseCompact(text);
      if (count > 0 || text.trim() == '0') return count;
    }
    return null;
  }

  int? _commentCountFrom(Map<String, dynamic> data) {
    for (final key in const [
      'commentsEntryPointHeaderRenderer',
      'commentsHeaderRenderer',
    ]) {
      final node = _findNamed(data, key);
      if (node == null) continue;
      final text =
          _text(node['commentCount']) ??
          _text(node['commentsCount']) ??
          _text(node['countText']) ??
          _text(node['contextualInfo']);
      if (text == null) continue;
      final count = AppFormat.parseCompact(text);
      if (count > 0 || text.contains('0')) return count;
    }
    return null;
  }

  Future<List<CommentModel>> comments(String videoId) async {
    var data = await _post('next', {'videoId': videoId});
    var items = _commentsFrom(data);
    if (items.isEmpty) {
      final token = _commentContinuation(data);
      if (token != null) {
        data = await _post('next', {'continuation': token});
        items = _commentsFrom(data);
      }
    }
    return items;
  }

  List<CommentModel> _commentsFrom(Map<String, dynamic> data) {
    final items = <CommentModel>[];
    _walk(data, (key, node) {
      if (items.length >= 40) return;
      if (key != 'commentRenderer' &&
          key != 'commentViewModel' &&
          key != 'commentEntityPayload') {
        return;
      }
      final properties = node['properties'];
      final text =
          _text(node['contentText']) ??
          _text(node['content']) ??
          (node['content'] is Map
              ? _text((node['content'] as Map)['content'])
              : null) ??
          _text(node['commentText']) ??
          (properties is Map ? _text(properties['content']) : null);
      final authorNode = node['author'];
      final author =
          _text(node['authorText']) ??
          _text(node['authorName']) ??
          _text(node['author']) ??
          (authorNode is Map ? _text(authorNode['displayName']) : null);
      if (text == null || author == null) return;
      items.add(
        CommentModel(
          author: author,
          channelId: _channelId(node),
          text: text,
          avatarUrl: _avatarUrl(node['authorThumbnail'] ?? node['authorPhoto']),
          likeCount: AppFormat.parseCompact(
            _text(node['voteCount']) ?? _text(node['likeCount']),
          ),
          publishedTime: _text(node['publishedTimeText']) ?? '',
          replyCount: AppFormat.parseCompact(_text(node['replyCount'])),
          hearted: node['creatorHeart'] != null || node['isHearted'] == true,
        ),
      );
    });
    return items;
  }

  String? _commentContinuation(Map<String, dynamic> data) {
    String? token;
    _walk(data, (key, node) {
      if (token != null || key != 'engagementPanelSectionListRenderer') return;
      final id = node['panelIdentifier'] ?? node['targetId'];
      final name = id is String ? id.toLowerCase() : '';
      if (!name.contains('comment')) return;
      final command = _findNamed(node, 'continuationCommand');
      final value = command?['token'];
      if (value is String && value.isNotEmpty) token = value;
    });
    if (token != null) return token;
    final panel = _findNamed(data, 'engagementPanelSectionListRenderer');
    final command = _findNamed(panel ?? data, 'continuationCommand');
    final value = command?['token'];
    if (value is String && value.isNotEmpty) return value;
    return null;
  }

  Future<UserProfileModel> fetchProfile() => fetchUserProfile();

  /// Display name, @handle or email, and a square avatar from the account menu.
  Future<UserProfileModel> fetchUserProfile() async {
    final session = _session();
    if (!session.signedIn) {
      _memoryProfile = UserProfileModel.guest;
      return UserProfileModel.guest;
    }
    final profile = await _refreshProfile();
    _memoryProfile = profile;
    return profile;
  }

  Future<UserProfileModel> _refreshProfile() async {
    final attempts = <Future<Map<String, dynamic>> Function()>[
      () => _post('account/account_menu', const {}),
      () => _post('account/accounts_list', const {}),
      () => _post('guide', const {}),
      () => _post('browse', {'browseId': 'FEwhat_to_watch'}),
    ];
    for (final attempt in attempts) {
      try {
        final data = await attempt();
        final profile =
            _profileFrom(data) ??
            _profileFromAccountItem(data) ??
            _profileFromLoose(data);
        if (profile != null) return profile;
      } catch (error) {
        debugPrint('Profile lookup skipped: $error');
      }
    }
    return _memoryProfile ??
        const UserProfileModel(signedIn: true, name: 'Signed in');
  }

  Future<HomeFeed> _guestHome({bool more = false}) async {
    final videos = await _guestVideos(more: more);
    return HomeFeed(
      videos: videos,
      chips: more ? const [] : AppCatalog.feedChips,
      continuation: videos.isEmpty ? null : _guestPageToken,
    );
  }

  Future<List<VideoModel>> _guestVideos({bool more = false}) async {
    final youtube = _youtube;
    if (youtube == null) return const [];
    try {
      if (!more || _guestPage == null) {
        _guestPage = await youtube.search.search('popular');
      } else {
        final next = await _guestPage!.nextPage();
        if (next == null || next.isEmpty) {
          _guestPage = null;
          return const [];
        }
        _guestPage = next;
      }
      return _guestPage!.map(mapVideo).toList();
    } catch (error) {
      debugPrint('Guest home fallback failed: $error');
      _guestPage = null;
      return const [];
    }
  }

  void close() => _client.close();

  Future<void> _ensureClientVersion() {
    final pending = _versionLoad;
    if (pending != null) return pending;
    final load = _loadClientVersion();
    _versionLoad = load;
    return load;
  }

  Future<void> _loadClientVersion() async {
    try {
      final response = await _client
          .get(
            Uri.parse('${AppConstants.youtubeOrigin}/'),
            headers: {
              'User-Agent': AppConstants.webUserAgent,
              'Accept-Language': 'en',
            },
          )
          .timeout(const Duration(seconds: 12));
      final version = RegExp(
        r'"INNERTUBE_CLIENT_VERSION":"([^"]+)"',
      ).firstMatch(response.body)?.group(1);
      if (version != null && version.startsWith('2.')) {
        _clientVersion = version;
      }
      final visitor = RegExp(
        r'"(?:VISITOR_DATA|visitorData)":"([^"]+)"',
      ).firstMatch(response.body)?.group(1);
      if (visitor != null && visitor.isNotEmpty) _visitorData = visitor;
    } catch (error) {
      debugPrint('Client version refresh skipped: $error');
    }
  }

  Future<Map<String, dynamic>> _post(
    String endpoint,
    Map<String, dynamic> body,
  ) async {
    await _ensureClientVersion();
    final uri = Uri.parse(
      '${AppConstants.innertubeBase}/$endpoint'
      '?key=${AppConstants.innertubeApiKey}&prettyPrint=false',
    );
    final response = await _client
        .post(
          uri,
          headers: _headers(),
          body: jsonEncode({'context': _context(), ...body}),
        )
        .timeout(const Duration(seconds: 20));
    if (response.statusCode >= 400) {
      throw HttpException(
        'Innertube $endpoint failed (${response.statusCode})',
      );
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) {
      throw const FormatException('Unexpected Innertube response');
    }
    return Map<String, dynamic>.from(decoded);
  }

  Map<String, dynamic> _context() {
    final chosen = _language?.call() ?? '';
    final locale = Platform.localeName.split(RegExp('[_-]'));
    final language = chosen.isNotEmpty
        ? chosen
        : locale.isEmpty || locale.first.isEmpty
        ? 'en'
        : locale.first;
    final region = locale.length > 1 && locale[1].isNotEmpty
        ? locale[1].toUpperCase()
        : 'US';
    return {
      'client': {
        'hl': language,
        'gl': region,
        'clientName': 'WEB',
        'clientVersion': _clientVersion,
        'platform': 'DESKTOP',
        'visitorData': ?_visitorData,
      },
      'user': {'lockedSafetyMode': false},
    };
  }

  Map<String, String> _headers() {
    final session = _session();
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
      'Origin': AppConstants.youtubeOrigin,
      'Referer': '${AppConstants.youtubeOrigin}/',
      'User-Agent': AppConstants.webUserAgent,
      'X-YouTube-Client-Name': '1',
      'X-YouTube-Client-Version': _clientVersion,
    };
    final cookie = session.cookieHeader;
    if (cookie != null && cookie.isNotEmpty) {
      headers['Cookie'] = cookie;
    }
    if (session.signedIn) headers['X-Goog-AuthUser'] = '0';
    final visitor = _visitorData;
    if (visitor != null && visitor.isNotEmpty) {
      headers['X-Goog-Visitor-Id'] = visitor;
    }
    final sapisid = session.sapisid ?? session.secure3pApisid;
    if (sapisid != null && sapisid.isNotEmpty) {
      headers['Authorization'] = CryptoUtils.sapisidAuthorization(
        sapisid: sapisid,
        secure1pApisid: cookie == null
            ? null
            : CryptoUtils.cookieValue(cookie, '__Secure-1PAPISID'),
        secure3pApisid: session.secure3pApisid,
      );
      headers['X-Origin'] = AppConstants.youtubeOrigin;
    }
    return headers;
  }

  InnertubeSearchPage _searchFrom(Map<String, dynamic> data) {
    final videos = <VideoModel>[];
    final shorts = <VideoModel>[];
    final channels = <ChannelModel>[];
    final playlists = <PlaylistModel>[];
    final seen = <String>{};
    String? continuation;
    _walk(data, (key, node) {
      if ((key == 'continuationItemRenderer' ||
              key == 'continuationItemViewModel') &&
          continuation == null) {
        final token = _continuationToken(node);
        if (token != null) continuation = token;
      }
      final short =
          key == 'reelItemRenderer' ||
          key == 'shortsLockupViewModel' ||
          (key == 'lockupViewModel' && _lockupIsShort(node)) ||
          _findNamed(node, 'reelWatchEndpoint') != null;
      final videoKey =
          key == 'videoRenderer' ||
          key == 'compactVideoRenderer' ||
          key == 'gridVideoRenderer' ||
          key == 'lockupViewModel' ||
          key == 'reelItemRenderer' ||
          key == 'shortsLockupViewModel';
      if (videoKey && videos.length + shorts.length < 24) {
        final mapped = key == 'lockupViewModel'
            ? _lockupVideo(node)
            : key == 'shortsLockupViewModel'
            ? _shortLockup(node)
            : _video(node);
        if (mapped != null && seen.add(mapped.id)) {
          if (short) {
            shorts.add(mapped);
          } else {
            videos.add(mapped);
          }
        }
      }
      if (_isChannelKey(key) && channels.length < 12) {
        final channel = _channel(node);
        if (channel != null && seen.add('channel:${channel.id}')) {
          channels.add(channel);
        }
      }
      if (_isPlaylistKey(key) && playlists.length < 12) {
        final playlist = _playlist(node);
        if (playlist != null && seen.add('playlist:${playlist.id}')) {
          playlists.add(playlist);
        }
      }
    });
    return InnertubeSearchPage(
      videos: videos,
      shorts: shorts,
      channels: channels,
      playlists: playlists,
      continuation: continuation,
    );
  }

  InnertubePage _pageFrom(Map<String, dynamic> data) {
    final videos = <VideoModel>[];
    final shorts = <ShortVideoModel>[];
    final seen = <String>{};
    String? continuation;
    _walk(data, (key, node) {
      if ((key == 'continuationItemRenderer' ||
              key == 'continuationItemViewModel') &&
          continuation == null) {
        final token = _continuationToken(node);
        if (token != null) continuation = token;
      }
      final short =
          key == 'reelItemRenderer' ||
          key == 'shortsLockupViewModel' ||
          (key == 'lockupViewModel' && _lockupIsShort(node));
      final video =
          key == 'videoRenderer' ||
          key == 'compactVideoRenderer' ||
          key == 'gridVideoRenderer' ||
          key == 'playlistVideoRenderer' ||
          key == 'playlistPanelVideoRenderer' ||
          (key == 'lockupViewModel' && !_lockupIsShort(node));
      if (!short && !video) return;
      final mapped = key == 'lockupViewModel'
          ? _lockupVideo(node)
          : key == 'shortsLockupViewModel'
          ? _shortLockup(node)
          : _video(node);
      if (mapped == null || !seen.add(mapped.id)) return;
      if (short) {
        shorts.add(ShortVideoModel.fromVideo(mapped));
      } else if (videos.length < 80) {
        videos.add(mapped);
      }
    });
    final header =
        _findNamed(data, 'playlistHeaderRenderer') ??
        _findNamed(data, 'playlistMetadataRenderer') ??
        _findNamed(data, 'pageHeaderViewModel');
    return InnertubePage(
      videos: videos,
      shorts: shorts,
      continuation: continuation,
      title: _text(header?['title']) ?? '',
    );
  }

  String? _continuationToken(Map<String, dynamic> node) {
    String? token;
    _walk(node, (key, child) {
      if (token != null || key != 'continuationCommand') return;
      final value = child['token'];
      if (value is String && value.isNotEmpty) token = value;
    });
    return token;
  }

  VideoModel? _shortLockup(Map<String, dynamic> node) {
    final id = _videoId(node);
    final overlay = node['overlayMetadata'];
    final primary = overlay is Map ? overlay['primaryText'] : null;
    final title =
        _text(primary) ??
        _text(node['headline']) ??
        _accessibilityTitle(node['accessibilityText']);
    if (id == null || title == null) return null;
    final image = _findNamed(node, 'image');
    final views = overlay is Map ? _text(overlay['secondaryText']) : null;
    return VideoModel(
      id: id,
      title: title,
      author: '',
      channelId: _channelId(node),
      thumbnailUrl: _sourceUrl(image),
      viewCount: AppFormat.parseCompact(views),
      publishedLabel: views ?? '',
    );
  }

  String? _accessibilityTitle(dynamic value) {
    if (value is! String) return null;
    final comma = value.indexOf(',');
    final title = (comma == -1 ? value : value.substring(0, comma)).trim();
    return title.isEmpty ? null : title;
  }

  VideoModel? _video(Map<String, dynamic> node) {
    final id = _videoId(node);
    final title =
        _text(node['title']) ??
        _text(node['headline']) ??
        _text(node['overlayMetadata']);
    if (id == null || title == null) return null;
    final views =
        _text(node['viewCountText']) ?? _text(node['shortViewCountText']) ?? '';
    return VideoModel(
      id: id,
      title: title,
      author:
          _text(node['ownerText']) ??
          _text(node['shortBylineText']) ??
          _text(node['longBylineText']) ??
          '',
      channelId: _channelId(node),
      description: _text(node['descriptionSnippet']) ?? '',
      thumbnailUrl: _thumbnail(node['thumbnail']),
      channelAvatarUrl: _channelAvatar(node),
      duration: _durationOf(node),
      viewCount: AppFormat.parseCompact(views),
      likeCount: _labeledCount(node, const ['like', "j'aime", 'jaime']),
      dislikeCount: _labeledCount(node, const ['dislike', "n'aime"]),
      commentCount: _labeledCount(node, const ['comment']),
      publishedLabel: _text(node['publishedTimeText']) ?? views,
      isLive: views.toLowerCase().contains('watching'),
    );
  }

  String? _videoId(Map<String, dynamic> node) {
    final direct = node['videoId'];
    if (direct is String && _isVideoId(direct)) return direct;
    return _findString(
      node['navigationEndpoint'] ?? node['onTap'],
      'videoId',
      0,
    );
  }

  String _channelId(Map<String, dynamic> node) {
    final direct = node['channelId'];
    if (direct is String && direct.isNotEmpty) return direct;
    return _findString(
          node['ownerText'] ?? node['shortBylineText'],
          'browseId',
          0,
        ) ??
        '';
  }

  String? _findString(dynamic node, String name, int depth) {
    if (node == null || depth > 8) return null;
    if (node is Map) {
      final map = Map<String, dynamic>.from(node);
      final value = map[name];
      if (value is String && (name != 'videoId' || _isVideoId(value))) {
        if (name == 'browseId' && !value.startsWith('UC')) {
          // keep searching
        } else {
          return value;
        }
      }
      for (final child in map.values) {
        final found = _findString(child, name, depth + 1);
        if (found != null) return found;
      }
    } else if (node is List) {
      for (final child in node) {
        final found = _findString(child, name, depth + 1);
        if (found != null) return found;
      }
    }
    return null;
  }

  bool _isVideoId(String value) => RegExp(r'^[\w-]{11}$').hasMatch(value);

  Map<String, dynamic>? _findNamed(dynamic node, String name, [int depth = 0]) {
    if (node == null || depth > 30) return null;
    if (node is Map) {
      final map = Map<String, dynamic>.from(node);
      final child = map[name];
      if (child is Map) return Map<String, dynamic>.from(child);
      for (final value in map.values) {
        final found = _findNamed(value, name, depth + 1);
        if (found != null) return found;
      }
    } else if (node is List) {
      for (final value in node) {
        final found = _findNamed(value, name, depth + 1);
        if (found != null) return found;
      }
    }
    return null;
  }

  void _walk(
    dynamic node,
    void Function(String key, Map<String, dynamic> value) on, [
    int depth = 0,
  ]) {
    if (node == null || depth > 32) return;
    if (node is Map) {
      final map = Map<String, dynamic>.from(node);
      for (final entry in map.entries) {
        if (entry.value is Map) {
          on(entry.key, Map<String, dynamic>.from(entry.value as Map));
        }
        _walk(entry.value, on, depth + 1);
      }
    } else if (node is List) {
      for (final value in node) {
        _walk(value, on, depth + 1);
      }
    }
  }

  String? _text(dynamic node) {
    if (node is String) {
      final trimmed = node.trim();
      return trimmed.isEmpty ? null : trimmed;
    }
    if (node is! Map) return null;
    final map = Map<String, dynamic>.from(node);
    for (final key in ['simpleText', 'content', 'text']) {
      final value = map[key];
      if (value is String && value.trim().isNotEmpty) return value.trim();
    }
    final runs = map['runs'];
    if (runs is List) {
      final buffer = StringBuffer();
      for (final run in runs) {
        if (run is Map && run['text'] is String) buffer.write(run['text']);
      }
      final value = buffer.toString().trim();
      if (value.isNotEmpty) return value;
    }
    return null;
  }

  UserProfileModel? _profileFrom(Map<String, dynamic> data) {
    final header = _findNamed(data, 'activeAccountHeaderRenderer');
    if (header == null) return null;
    final name = _text(header['accountName']);
    final handle = _handleFrom(header);
    final email = _emailFrom(header);
    final avatar = _avatarUrl(header['accountPhoto']);
    if (name == null && handle == null && email == null && avatar.isEmpty) {
      return null;
    }
    return UserProfileModel(
      signedIn: true,
      name: name ?? 'Signed in',
      handle: handle,
      email: email,
      avatarUrl: avatar,
    );
  }

  UserProfileModel? _profileFromAccountItem(Map<String, dynamic> data) {
    String? email;
    Map<String, dynamic>? selected;
    Map<String, dynamic>? fallback;
    _walk(data, (key, node) {
      if (key == 'googleAccountHeaderRenderer') {
        email ??= _emailFrom(node);
      }
      if (key != 'accountItemRenderer') return;
      if (node['isDisabled'] == true) return;
      if (_text(node['accountName']) == null) return;
      fallback ??= node;
      if (node['isSelected'] == true) selected = node;
    });
    final node = selected ?? fallback;
    if (node == null) return null;
    final name = _text(node['accountName']);
    if (name == null || name == 'Signed in') return null;
    return UserProfileModel(
      signedIn: true,
      name: name,
      handle: _handleFrom(node),
      email: _emailFrom(node) ?? email,
      avatarUrl: _avatarUrl(node['accountPhoto']),
    );
  }

  UserProfileModel? _profileFromLoose(Map<String, dynamic> data) {
    String? name;
    String? handle;
    var avatar = '';
    _walk(data, (key, node) {
      name ??= _text(node['accountName']);
      handle ??= _handleFrom(node);
      if (avatar.isEmpty) {
        final photo = _avatarUrl(
          node['accountPhoto'] ?? node['avatar'] ?? node['thumbnail'],
        );
        if (photo.isNotEmpty && key.toLowerCase().contains('account')) {
          avatar = photo;
        }
      }
    });
    if ((name == null || name == 'Signed in') && avatar.isEmpty) return null;
    return UserProfileModel(
      signedIn: true,
      name: name ?? 'Signed in',
      handle: handle,
      avatarUrl: avatar,
    );
  }

  String? _tabParams(Map<String, dynamic> data, List<String> titles) {
    String? params;
    _walk(data, (key, node) {
      if (params != null) return;
      if (key != 'tabRenderer' && key != 'chipCloudChipRenderer') return;
      final title = (_text(node['title']) ?? _text(node['text']) ?? '')
          .toLowerCase();
      if (!titles.any(title.contains)) return;
      final endpoint = _findNamed(node, 'browseEndpoint');
      final value = endpoint?['params'];
      if (value is String && value.isNotEmpty) params = value;
    });
    return params;
  }

  UserLibrary _mergeGuide(UserLibrary library, Map<String, dynamic> guide) {
    final playlists = [...library.playlists];
    final subscriptions = [...library.subscriptions];
    final seenPlaylists = playlists.map((item) => item.id).toSet();
    final seenChannels = subscriptions.map((item) => item.id).toSet();
    PlaylistModel? watchLater = library.watchLater;
    PlaylistModel? liked = library.likedVideos;
    _walk(guide, (key, node) {
      if (key != 'guideEntryRenderer' && !_isPlaylistKey(key)) return;
      final playlist = _playlist(node) ?? _guidePlaylist(node);
      if (playlist != null) {
        switch (_libraryBucket(playlist)) {
          case _LibraryBucket.watchLater:
            watchLater ??= playlist;
          case _LibraryBucket.liked:
            liked ??= playlist;
          case _LibraryBucket.history:
            break;
          case _LibraryBucket.user:
            if (seenPlaylists.add(playlist.id) && playlists.length < 40) {
              playlists.add(playlist);
            }
        }
      }
      final channel = _channel(node);
      if (channel != null &&
          seenChannels.add(channel.id) &&
          subscriptions.length < 40) {
        subscriptions.add(channel);
      }
    });
    return UserLibrary(
      history: library.history,
      watchLater: watchLater,
      likedVideos: liked,
      subscriptions: subscriptions,
      playlists: playlists,
    );
  }

  PlaylistModel? _guidePlaylist(Map<String, dynamic> node) {
    final endpoint = _findNamed(node, 'browseEndpoint');
    final raw = endpoint?['browseId'];
    if (raw is! String || raw.isEmpty) return null;
    final id = raw.startsWith('VL') && raw.length > 2 ? raw.substring(2) : raw;
    if (!id.startsWith('PL') && id != 'WL' && id != 'LL') return null;
    final title = _text(node['formattedTitle']) ?? _text(node['title']);
    if (title == null) return null;
    return PlaylistModel(id: id, title: title, thumbnailUrl: _thumbnail(node));
  }

  String? _handleFrom(Map<String, dynamic> header) {
    final direct = _text(header['channelHandle']);
    if (direct != null) {
      return direct.startsWith('@') ? direct : '@$direct';
    }
    final byline = _text(header['accountByline']);
    if (byline != null && byline.startsWith('@')) return byline;
    return null;
  }

  String? _emailFrom(Map<String, dynamic> header) {
    final candidates = [
      _text(header['email']),
      _text(header['accountEmail']),
      _text(header['accountByline']),
    ];
    final pattern = RegExp(r'[\w.+\-]+@[\w.\-]+\.\w+');
    for (final value in candidates) {
      if (value == null || value.startsWith('@')) continue;
      final match = pattern.firstMatch(value);
      if (match != null) return match.group(0);
    }
    return null;
  }

  Future<List<FeedChipModel>> _accountChipsFromHomePage() async {
    if (!_session().signedIn) return const [];
    try {
      await _ensureClientVersion();
      final headers = _headers()
        ..remove('Content-Type')
        ..['Accept'] = 'text/html,application/xhtml+xml';
      final response = await _client
          .get(Uri.parse('${AppConstants.youtubeOrigin}/'), headers: headers)
          .timeout(const Duration(seconds: 20));
      if (response.statusCode >= 400) return const [];
      final data =
          _jsonObjectAfter(response.body, 'var ytInitialData = ') ??
          _jsonObjectAfter(response.body, 'ytInitialData = ');
      if (data == null) return const [];
      return _chipsFrom(data);
    } catch (error) {
      debugPrint('Account chips unavailable: $error');
      return const [];
    }
  }

  Map<String, dynamic>? _jsonObjectAfter(String source, String marker) {
    final markerAt = source.indexOf(marker);
    if (markerAt < 0) return null;
    final start = source.indexOf('{', markerAt + marker.length);
    if (start < 0) return null;
    var depth = 0;
    var inString = false;
    var escape = false;
    for (var index = start; index < source.length; index++) {
      final char = source[index];
      if (inString) {
        if (escape) {
          escape = false;
        } else if (char == '\\') {
          escape = true;
        } else if (char == '"') {
          inString = false;
        }
        continue;
      }
      if (char == '"') {
        inString = true;
      } else if (char == '{') {
        depth++;
      } else if (char == '}') {
        depth--;
        if (depth == 0) {
          final decoded = jsonDecode(source.substring(start, index + 1));
          if (decoded is Map) return Map<String, dynamic>.from(decoded);
          return null;
        }
      }
    }
    return null;
  }

  List<FeedChipModel> _chipsFrom(Map<String, dynamic> data) {
    Map<String, dynamic>? bar;
    _walk(data, (key, node) {
      if (bar != null) return;
      if (key == 'feedFilterChipBarRenderer' ||
          key == 'feedFilterChipBarViewModel' ||
          key == 'chipBarViewModel' ||
          key == 'chipCloudRenderer') {
        bar = node;
      }
    });
    final chips = <FeedChipModel>[];
    final seen = <String>{};
    void take(String key, Map<String, dynamic> node) {
      if (key != 'chipCloudChipRenderer' &&
          key != 'chipViewModel' &&
          key != 'chipCloudChipViewModel') {
        return;
      }
      final label =
          _text(node['text']) ??
          _text(node['displayText']) ??
          _text(node['chipText']) ??
          _text(node['title']);
      if (label == null || label.length > 48) return;
      final endpoint = _findNamed(node, 'browseEndpoint');
      final params = endpoint?['params'];
      final command = _findNamed(node, 'continuationCommand');
      final token = command?['token'];
      final hasParams = params is String && params.isNotEmpty;
      final hasToken = token is String && token.isNotEmpty;
      final selected = node['isSelected'] == true || node['selected'] == true;
      if (!hasParams && !hasToken && !selected && chips.isNotEmpty) return;
      if (!seen.add(label.toLowerCase())) return;
      final id = chips.isEmpty
          ? 'all'
          : _chipId(label, chips.length, chips.map((chip) => chip.id));
      chips.add(
        FeedChipModel(
          id: id,
          label: label,
          query: id == 'all' ? null : label,
          params: id == 'all' || !hasParams ? null : params,
          continuationToken: id == 'all' || !hasToken ? null : token,
        ),
      );
    }

    if (bar != null) {
      _walk(bar!, take);
    }
    if (chips.isEmpty) {
      _walk(data, take);
    }
    return chips;
  }

  String _chipId(String label, int index, Iterable<String> used) {
    final slug = label.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');
    var id = slug.replaceAll(RegExp(r'^-+|-+$'), '');
    if (id.isEmpty || id == 'all') id = 'chip-$index';
    if (used.contains(id)) id = '$id-$index';
    return id;
  }

  UserLibrary _libraryFrom(Map<String, dynamic> data) {
    final history = <VideoModel>[];
    final subscriptions = <ChannelModel>[];
    final playlists = <PlaylistModel>[];
    PlaylistModel? watchLater;
    PlaylistModel? likedVideos;
    final seenVideos = <String>{};
    final seenChannels = <String>{};
    final seenPlaylists = <String>{};

    void takePlaylist(PlaylistModel playlist) {
      switch (_libraryBucket(playlist)) {
        case _LibraryBucket.watchLater:
          watchLater ??= playlist;
        case _LibraryBucket.liked:
          likedVideos ??= playlist;
        case _LibraryBucket.history:
          break;
        case _LibraryBucket.user:
          if (seenPlaylists.add(playlist.id) && playlists.length < 40) {
            playlists.add(playlist);
          }
      }
    }

    _walk(data, (key, node) {
      final title = (_text(node['title']) ?? '').toLowerCase();
      if (key == 'shelfRenderer' || key == 'richShelfRenderer') {
        if (title.contains('history')) {
          _collectVideos(
            node['content'] ?? node['contents'],
            history,
            seenVideos,
          );
        }
        if (title.contains('subscription')) {
          _collectChannels(
            node['content'] ?? node['contents'],
            subscriptions,
            seenChannels,
          );
        }
      }
      if (_isPlaylistKey(key)) {
        final playlist = _playlist(node);
        if (playlist != null) takePlaylist(playlist);
      }
      if (key == 'lockupViewModel') {
        final playlist = _lockupPlaylist(node);
        if (playlist != null) takePlaylist(playlist);
      }
    });
    return UserLibrary(
      history: history,
      watchLater: watchLater,
      likedVideos: likedVideos,
      subscriptions: subscriptions,
      playlists: playlists,
    );
  }

  void _collectVideos(dynamic node, List<VideoModel> into, Set<String> seen) {
    _walk(node, (key, child) {
      if (into.length >= 24) return;
      if (key != 'videoRenderer' &&
          key != 'compactVideoRenderer' &&
          key != 'gridVideoRenderer' &&
          key != 'lockupViewModel') {
        return;
      }
      final video = key == 'lockupViewModel'
          ? _lockupVideo(child)
          : _video(child);
      if (video != null && seen.add(video.id)) into.add(video);
    });
  }

  void _collectChannels(
    dynamic node,
    List<ChannelModel> into,
    Set<String> seen,
  ) {
    _walk(node, (key, child) {
      if (into.length >= 40 || !_isChannelKey(key)) return;
      final channel = _channel(child);
      if (channel != null && seen.add(channel.id)) into.add(channel);
    });
  }

  bool _isPlaylistKey(String key) {
    return key == 'playlistRenderer' ||
        key == 'gridPlaylistRenderer' ||
        key == 'compactPlaylistRenderer';
  }

  bool _isChannelKey(String key) {
    return key == 'channelRenderer' ||
        key == 'gridChannelRenderer' ||
        key == 'compactChannelRenderer' ||
        key == 'channelListItemRenderer';
  }

  UserLibrary _mergeLibrary(UserLibrary base, UserLibrary extra) {
    return UserLibrary(
      history: base.history.isNotEmpty ? base.history : extra.history,
      watchLater: base.watchLater ?? extra.watchLater,
      likedVideos: base.likedVideos ?? extra.likedVideos,
      subscriptions: base.subscriptions.isNotEmpty
          ? base.subscriptions
          : extra.subscriptions,
      playlists: base.playlists.isNotEmpty ? base.playlists : extra.playlists,
    );
  }

  UserLibrary _withLibrary(
    UserLibrary library, {
    List<VideoModel>? history,
    List<ChannelModel>? subscriptions,
  }) {
    return UserLibrary(
      history: history ?? library.history,
      watchLater: library.watchLater,
      likedVideos: library.likedVideos,
      subscriptions: subscriptions ?? library.subscriptions,
      playlists: library.playlists,
    );
  }

  List<ChannelModel> _channelsFrom(Map<String, dynamic> data) {
    final channels = <ChannelModel>[];
    final seen = <String>{};
    _walk(data, (key, node) {
      if (channels.length >= 40) return;
      ChannelModel? channel;
      if (_isChannelKey(key)) channel = _channel(node);
      if (key == 'lockupViewModel') channel = _lockupChannel(node);
      if (channel != null && seen.add(channel.id)) channels.add(channel);
    });
    return channels;
  }

  _LibraryBucket _libraryBucket(PlaylistModel playlist) {
    final id = playlist.id.toUpperCase();
    final title = playlist.title.toLowerCase();
    if (id == 'WL' || title.contains('watch later')) {
      return _LibraryBucket.watchLater;
    }
    if (id == 'LL' || title == 'liked videos' || title == 'liked video') {
      return _LibraryBucket.liked;
    }
    if (id == 'FEHISTORY' ||
        title == 'history' ||
        title.contains('watch history')) {
      return _LibraryBucket.history;
    }
    return _LibraryBucket.user;
  }

  ChannelBrowse _channelBrowse(Map<String, dynamic> data) {
    var handle = '';
    var subscribed = false;
    var title = '';
    var avatar = '';
    _walk(data, (key, node) {
      if (key == 'subscribeButtonRenderer' ||
          key == 'subscribeButtonViewModel') {
        final value = node['subscribed'] ?? node['isSubscribed'];
        if (value is bool) subscribed = value;
      }
      if (title.isEmpty &&
          (key == 'channelMetadataRenderer' ||
              key == 'pageHeaderViewModel' ||
              key == 'c4TabbedHeaderRenderer' ||
              key == 'interactiveTabbedHeaderRenderer')) {
        title =
            _text(node['title']) ??
            _text(node['channelTitle']) ??
            _text(node['name']) ??
            '';
      }
      if (avatar.isEmpty &&
          (key == 'channelMetadataRenderer' ||
              key == 'pageHeaderViewModel' ||
              key == 'c4TabbedHeaderRenderer')) {
        avatar = _avatarUrl(node['avatar'] ?? node['thumbnail']);
      }
      if (handle.isNotEmpty) return;
      final raw =
          _text(node['channelHandleText']) ??
          _text(node['channelHandle']) ??
          (node['canonicalBaseUrl'] is String
              ? node['canonicalBaseUrl'] as String
              : null);
      if (raw == null || !raw.contains('@')) return;
      final start = raw.indexOf('@');
      final slash = raw.indexOf('/', start);
      handle = slash == -1 ? raw.substring(start) : raw.substring(start, slash);
    });
    final page = _pageFrom(data);
    return ChannelBrowse(
      handle: handle,
      subscribed: subscribed,
      title: title,
      avatarUrl: avatar,
      videos: page.videos,
      shorts: page.shorts,
    );
  }

  PlaylistModel? _lockupPlaylist(Map<String, dynamic> node) {
    final type = node['contentType'];
    final upper = type is String ? type.toUpperCase() : '';
    if (upper.isNotEmpty && !upper.contains('PLAYLIST')) return null;
    final rawId = node['contentId'];
    if (rawId is! String || rawId.isEmpty) return null;
    var id = rawId.startsWith('VL') && rawId.length > 2
        ? rawId.substring(2)
        : rawId;
    final known = id.startsWith('PL') || id == 'WL' || id == 'LL';
    if (upper.isEmpty && !known) return null;
    final metadata = _findNamed(node, 'lockupMetadataViewModel');
    final title = _text(metadata?['title']);
    if (title == null) return null;
    final image = _findNamed(node, 'thumbnailViewModel')?['image'];
    return PlaylistModel(
      id: id,
      title: title,
      thumbnailUrl: _sourceUrl(image),
    );
  }

  ChannelModel? _lockupChannel(Map<String, dynamic> node) {
    final type = node['contentType'];
    if (type is! String || !type.toUpperCase().contains('CHANNEL')) return null;
    final rawId = node['contentId'];
    if (rawId is! String || !rawId.startsWith('UC')) return null;
    final metadata = _findNamed(node, 'lockupMetadataViewModel');
    final title = _text(metadata?['title']);
    if (title == null) return null;
    final image = _findNamed(node, 'avatarViewModel')?['image'];
    return ChannelModel(
      id: rawId,
      title: title,
      avatarUrl: _sourceUrl(image),
    );
  }

  PlaylistModel? _playlist(Map<String, dynamic> node) {
    final id = node['playlistId'] is String
        ? node['playlistId'] as String
        : _findString(node, 'playlistId', 0);
    final title = _text(node['title']);
    if (id == null || id.isEmpty || title == null) return null;
    final countText =
        _text(node['videoCountText']) ?? _text(node['videoCountShortText']);
    final count = countText == null ? null : AppFormat.parseCompact(countText);
    return PlaylistModel(
      id: id,
      title: title,
      author: _text(node['shortBylineText']) ?? '',
      thumbnailUrl: _thumbnail(node['thumbnail']),
      videoCount: count == 0 ? null : count,
    );
  }

  ChannelModel? _channel(Map<String, dynamic> node) {
    final id = node['channelId'] is String
        ? node['channelId'] as String
        : _findString(node, 'browseId', 0);
    final title =
        _text(node['title']) ??
        _text(node['displayName']) ??
        _text(node['formattedTitle']);
    if (id == null || !id.startsWith('UC') || title == null) return null;
    final subscribers = _text(node['subscriberCountText']);
    final handle = _text(node['channelHandle']);
    return ChannelModel(
      id: id,
      title: title,
      handle: handle == null
          ? ''
          : (handle.startsWith('@') ? handle : '@$handle'),
      avatarUrl: _avatarUrl(node['thumbnail']),
      subscriberCount: subscribers == null
          ? null
          : AppFormat.parseCompact(subscribers),
    );
  }

  bool _lockupIsShort(Map<String, dynamic> node) {
    final type = node['contentType'];
    return type is String && type.toUpperCase().contains('SHORT');
  }

  VideoModel? _lockupVideo(Map<String, dynamic> node) {
    final type = node['contentType'];
    if (type is String && type.isNotEmpty) {
      final upper = type.toUpperCase();
      final video = upper.contains('VIDEO') || upper.contains('SHORT');
      if (!video) return null;
    }
    final rawId = node['contentId'];
    final id = rawId is String && _isVideoId(rawId) ? rawId : _videoId(node);
    if (id == null) return null;
    final metadata = _findNamed(node, 'lockupMetadataViewModel');
    final title = _text(metadata?['title']);
    if (title == null) return null;
    final parts = <String>[];
    final rows = _findNamed(
      metadata,
      'contentMetadataViewModel',
    )?['metadataRows'];
    if (rows is List) {
      for (final row in rows) {
        if (row is! Map) continue;
        final rowParts = row['metadataParts'];
        if (rowParts is! List) continue;
        for (final part in rowParts) {
          final text = _text(part);
          if (text != null && text != title) parts.add(text);
        }
      }
    }
    final views = parts.length > 1 ? parts[1] : '';
    final image = _findNamed(node, 'thumbnailViewModel')?['image'];
    return VideoModel(
      id: id,
      title: title,
      author: parts.isEmpty ? '' : parts.first,
      channelId: _channelId(node),
      thumbnailUrl: _sourceUrl(image),
      channelAvatarUrl: _channelAvatar(node),
      duration: _durationOf(node),
      viewCount: AppFormat.parseCompact(views),
      likeCount: _labeledCount(node, const ['like', "j'aime", 'jaime']),
      dislikeCount: _labeledCount(node, const ['dislike', "n'aime"]),
      commentCount: _labeledCount(node, const ['comment']),
      publishedLabel: parts.length > 2 ? parts.last : views,
      isLive: views.toLowerCase().contains('watching'),
    );
  }

  Duration? _durationOf(Map<String, dynamic> node) {
    final direct = AppFormat.parseClock(_text(node['lengthText']));
    if (direct != null) return direct;
    final overlay = _findNamed(node, 'thumbnailOverlayTimeStatusRenderer');
    final badge = AppFormat.parseClock(_text(overlay?['text']));
    if (badge != null) return badge;
    Duration? spoken;
    _walk(node, (key, child) {
      if (spoken != null) return;
      if (key != 'accessibility' &&
          key != 'accessibilityData' &&
          key != 'accessibilityText') {
        return;
      }
      final label =
          _text(child) ??
          (child['label'] is String ? child['label'] as String : null);
      spoken = AppFormat.parseSpokenDuration(label);
    });
    return spoken;
  }

  int? _labeledCount(Map<String, dynamic> node, List<String> labels) {
    final texts = <String>[];
    _walk(node, (key, child) {
      if (key != 'accessibility' &&
          key != 'accessibilityData' &&
          key != 'accessibilityText' &&
          key != 'text') {
        return;
      }
      final label =
          _text(child) ??
          (child['label'] is String ? child['label'] as String : null);
      if (label != null) texts.add(label);
    });
    for (final text in texts) {
      final count = AppFormat.labeledCount(text, labels);
      if (count != null) return count;
    }
    return null;
  }

  String _channelAvatar(Map<String, dynamic> node) {
    final linked = _findNamed(node, 'channelThumbnailWithLinkRenderer');
    if (linked != null) {
      final url = _avatarUrl(linked['thumbnail']);
      if (url.isNotEmpty) return url;
    }
    final avatar = _findNamed(node, 'avatarViewModel');
    if (avatar != null) {
      final url = _sourceUrl(avatar['image']);
      if (url.isNotEmpty) return url;
    }
    return '';
  }

  String _sourceUrl(dynamic node) {
    if (node is! Map) return '';
    final sources = node['sources'];
    if (sources is List && sources.isNotEmpty) {
      final last = sources.last;
      if (last is Map && last['url'] is String) {
        final url = last['url'] as String;
        return url.startsWith('//') ? 'https:$url' : url;
      }
    }
    return _thumbnail(node);
  }

  String _avatarUrl(dynamic node) {
    if (node is! Map) return _thumbnail(node);
    final direct = node['url'];
    if (direct is String && direct.isNotEmpty) {
      return direct.startsWith('//') ? 'https:$direct' : direct;
    }
    final thumbs = Map<String, dynamic>.from(node)['thumbnails'];
    if (thumbs is! List || thumbs.isEmpty) {
      final sourced = _sourceUrl(node);
      if (sourced.isNotEmpty) return sourced;
      return _thumbnail(node);
    }
    Map<String, dynamic>? square;
    Map<String, dynamic>? best;
    for (final item in thumbs) {
      if (item is! Map || item['url'] is! String) continue;
      final map = Map<String, dynamic>.from(item);
      best = map;
      final width = map['width'];
      final height = map['height'];
      if (width is num && height is num && width == height) square = map;
    }
    final chosen = square ?? best;
    if (chosen == null) return '';
    final url = chosen['url'] as String;
    return url.startsWith('//') ? 'https:$url' : url;
  }

  String _thumbnail(dynamic node) {
    if (node is! Map) return '';
    final thumbs = Map<String, dynamic>.from(node)['thumbnails'];
    if (thumbs is! List || thumbs.isEmpty) return '';
    final last = thumbs.last;
    if (last is! Map || last['url'] is! String) return '';
    final url = last['url'] as String;
    return url.startsWith('//') ? 'https:$url' : url;
  }
}

class ChannelBrowse {
  const ChannelBrowse({
    this.handle = '',
    this.subscribed = false,
    this.title = '',
    this.avatarUrl = '',
    this.videos = const [],
    this.shorts = const [],
  });

  final String handle;
  final bool subscribed;
  final String title;
  final String avatarUrl;
  final List<VideoModel> videos;
  final List<ShortVideoModel> shorts;
}

enum _LibraryBucket { watchLater, liked, history, user }

enum VideoRating { none, liked, disliked }
