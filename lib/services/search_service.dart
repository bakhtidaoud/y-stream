import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../core/constants.dart';
import '../models/channel_model.dart';
import '../models/playlist_model.dart';
import '../models/short_video_model.dart';
import '../models/video_model.dart';
import 'innertube_api_service.dart';
import 'youtube_mappers.dart';

enum SearchHitKind { video, shorts, channel, playlist }

enum SearchSort { relevance, uploadDate, viewCount, rating }

enum SearchTypeFilter { all, video, channel, playlist, shorts }

enum SearchUploadDate { any, lastHour, today, week, month, year }

enum SearchDuration { any, underFour, fourToTwenty, overTwenty }

enum SearchFeature { fourK, hd, subtitles, live }

/// Combined YouTube search filters. Each group is one choice, except features.
class SearchFilterOptions {
  const SearchFilterOptions({
    this.sort = SearchSort.relevance,
    this.type = SearchTypeFilter.all,
    this.uploadDate = SearchUploadDate.any,
    this.duration = SearchDuration.any,
    this.features = const {},
  });

  final SearchSort sort;
  final SearchTypeFilter type;
  final SearchUploadDate uploadDate;
  final SearchDuration duration;
  final Set<SearchFeature> features;

  bool get isDefault =>
      sort == SearchSort.relevance &&
      type == SearchTypeFilter.all &&
      uploadDate == SearchUploadDate.any &&
      duration == SearchDuration.any &&
      features.isEmpty;

  SearchFilterOptions copyWith({
    SearchSort? sort,
    SearchTypeFilter? type,
    SearchUploadDate? uploadDate,
    SearchDuration? duration,
    Set<SearchFeature>? features,
  }) {
    return SearchFilterOptions(
      sort: sort ?? this.sort,
      type: type ?? this.type,
      uploadDate: uploadDate ?? this.uploadDate,
      duration: duration ?? this.duration,
      features: features ?? this.features,
    );
  }

  /// InnerTube `params` protobuf for `/youtubei/v1/search`.
  String? get params {
    final nested = <int>[];
    _varintField(nested, 1, switch (uploadDate) {
      SearchUploadDate.any => 0,
      SearchUploadDate.lastHour => 1,
      SearchUploadDate.today => 2,
      SearchUploadDate.week => 3,
      SearchUploadDate.month => 4,
      SearchUploadDate.year => 5,
    });
    _varintField(nested, 2, switch (type) {
      SearchTypeFilter.all => 0,
      SearchTypeFilter.video => 1,
      SearchTypeFilter.channel => 2,
      SearchTypeFilter.playlist => 3,
      SearchTypeFilter.shorts => 9,
    });
    _varintField(nested, 3, switch (duration) {
      SearchDuration.any => 0,
      SearchDuration.overTwenty => 2,
      SearchDuration.underFour => 4,
      SearchDuration.fourToTwenty => 5,
    });
    _boolField(nested, 4, features.contains(SearchFeature.hd));
    _boolField(nested, 5, features.contains(SearchFeature.subtitles));
    _boolField(nested, 8, features.contains(SearchFeature.live));
    _boolField(nested, 14, features.contains(SearchFeature.fourK));

    final root = <int>[];
    _varintField(root, 1, switch (sort) {
      SearchSort.relevance => 0,
      SearchSort.rating => 1,
      SearchSort.uploadDate => 2,
      SearchSort.viewCount => 3,
    });
    if (nested.isNotEmpty) {
      _key(root, 2, 2);
      root.addAll(_varint(nested.length));
      root.addAll(nested);
    }
    if (root.isEmpty) return null;
    return base64Encode(root);
  }

  String get signature =>
      '${sort.name}|${type.name}|${uploadDate.name}|${duration.name}|${features.map((item) => item.name).join(',')}';
}

void _key(List<int> out, int field, int wire) {
  out.addAll(_varint((field << 3) | wire));
}

void _varintField(List<int> out, int field, int value) {
  if (value == 0) return;
  _key(out, field, 0);
  out.addAll(_varint(value));
}

void _boolField(List<int> out, int field, bool value) {
  if (!value) return;
  _key(out, field, 0);
  out.add(1);
}

List<int> _varint(int value) {
  final bytes = <int>[];
  var rest = value;
  while (rest > 0x7f) {
    bytes.add((rest & 0x7f) | 0x80);
    rest >>= 7;
  }
  bytes.add(rest);
  return bytes;
}

enum SearchFacet {
  videos,
  channels,
  playlists,
  movies,
  live,
  hd,
  fourK,
  subtitles,
  creativeCommons,
  shortDuration,
  longDuration,
  lastHour,
  today,
  lastWeek,
  lastMonth,
  lastYear,
  uploadDate,
  viewCount,
  rating,
}

class SearchOptions {
  const SearchOptions({this.facet = SearchFacet.videos});

  final SearchFacet facet;

  SearchFilter get filter {
    switch (facet) {
      case SearchFacet.videos:
        return TypeFilters.video;
      case SearchFacet.channels:
        return TypeFilters.channel;
      case SearchFacet.playlists:
        return TypeFilters.playlist;
      case SearchFacet.movies:
        return TypeFilters.movie;
      case SearchFacet.live:
        return FeatureFilters.live;
      case SearchFacet.hd:
        return FeatureFilters.hd;
      case SearchFacet.fourK:
        return FeatureFilters.v4k;
      case SearchFacet.subtitles:
        return FeatureFilters.subTitles;
      case SearchFacet.creativeCommons:
        return FeatureFilters.creativeCommons;
      case SearchFacet.shortDuration:
        return DurationFilters.short;
      case SearchFacet.longDuration:
        return DurationFilters.long;
      case SearchFacet.lastHour:
        return UploadDateFilter.lastHour;
      case SearchFacet.today:
        return UploadDateFilter.today;
      case SearchFacet.lastWeek:
        return UploadDateFilter.lastWeek;
      case SearchFacet.lastMonth:
        return UploadDateFilter.lastMonth;
      case SearchFacet.lastYear:
        return UploadDateFilter.lastYear;
      case SearchFacet.uploadDate:
        return SortFilters.uploadDate;
      case SearchFacet.viewCount:
        return SortFilters.viewCount;
      case SearchFacet.rating:
        return SortFilters.rating;
    }
  }

  String get label {
    switch (facet) {
      case SearchFacet.videos:
        return 'Videos';
      case SearchFacet.channels:
        return 'Channels';
      case SearchFacet.playlists:
        return 'Playlists';
      case SearchFacet.movies:
        return 'Movies';
      case SearchFacet.live:
        return 'Live';
      case SearchFacet.hd:
        return 'HD';
      case SearchFacet.fourK:
        return '4K';
      case SearchFacet.subtitles:
        return 'Subtitles';
      case SearchFacet.creativeCommons:
        return 'Creative Commons';
      case SearchFacet.shortDuration:
        return 'Under 4 minutes';
      case SearchFacet.longDuration:
        return 'Over 20 minutes';
      case SearchFacet.lastHour:
        return 'Last hour';
      case SearchFacet.today:
        return 'Today';
      case SearchFacet.lastWeek:
        return 'This week';
      case SearchFacet.lastMonth:
        return 'This month';
      case SearchFacet.lastYear:
        return 'This year';
      case SearchFacet.uploadDate:
        return 'Upload date';
      case SearchFacet.viewCount:
        return 'View count';
      case SearchFacet.rating:
        return 'Rating';
    }
  }
}

class SearchHit {
  const SearchHit.video(VideoModel this.video)
    : kind = SearchHitKind.video,
      channel = null,
      playlist = null;

  const SearchHit.shorts(VideoModel this.video)
    : kind = SearchHitKind.shorts,
      channel = null,
      playlist = null;

  const SearchHit.channel(ChannelModel this.channel)
    : kind = SearchHitKind.channel,
      video = null,
      playlist = null;

  const SearchHit.playlist(PlaylistModel this.playlist)
    : kind = SearchHitKind.playlist,
      video = null,
      channel = null;

  final SearchHitKind kind;
  final VideoModel? video;
  final ChannelModel? channel;
  final PlaylistModel? playlist;
}

class ChannelDetails {
  const ChannelDetails({
    required this.channel,
    required this.uploads,
    this.viewCount,
    this.joinDate = '',
    this.country = '',
    this.subscribed = false,
    this.links = const [],
  });

  final ChannelModel channel;
  final List<VideoModel> uploads;
  final int? viewCount;
  final String joinDate;
  final String country;
  final bool subscribed;
  final List<String> links;
}

class PlaylistDetails {
  const PlaylistDetails({required this.playlist, required this.videos});

  final PlaylistModel playlist;
  final List<VideoModel> videos;
}

class YouTubeSearchPage {
  const YouTubeSearchPage({required this.hits, this.continuation});

  final List<SearchHit> hits;
  final String? continuation;
}

class SearchService {
  SearchService(this._yt, {this._innertube, http.Client? client})
    : _http = client ?? http.Client();

  final YoutubeExplode _yt;
  final InnertubeApiService? _innertube;
  final http.Client _http;
  Timer? _suggestDebounce;
  Completer<List<String>>? _suggestCompleter;
  SearchList? _fallbackPage;
  String? _fallbackKey;
  static const _historyKey = 'ystream.search.history';
  static const _historyLimit = 15;
  static const _fallbackToken = 'ystream.search.explode';

  void close() {
    _suggestDebounce?.cancel();
    final pending = _suggestCompleter;
    if (pending != null && !pending.isCompleted) {
      pending.complete(const []);
    }
    _http.close();
  }

  /// Live autocomplete. Calls are debounced by 300ms.
  Future<List<String>> suggestions(String query) {
    _suggestDebounce?.cancel();
    final previous = _suggestCompleter;
    if (previous != null && !previous.isCompleted) {
      previous.complete(const []);
    }
    final completer = Completer<List<String>>();
    _suggestCompleter = completer;
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      completer.complete(const []);
      return completer.future;
    }
    _suggestDebounce = Timer(const Duration(milliseconds: 300), () async {
      final items = await _suggestNow(trimmed);
      if (!completer.isCompleted) completer.complete(items);
    });
    return completer.future;
  }

  Future<List<String>> _suggestNow(String query) async {
    try {
      final uri = Uri.https('suggestqueries.google.com', '/complete/search', {
        'client': 'youtube',
        'ds': 'yt',
        'q': query,
      });
      final response = await _http
          .get(uri, headers: {'User-Agent': AppConstants.webUserAgent})
          .timeout(const Duration(seconds: 8));
      if (response.statusCode >= 400) {
        throw Exception('Suggest failed (${response.statusCode})');
      }
      return _parseSuggestions(response.body);
    } catch (error) {
      debugPrint('Suggest queries failed: $error');
      try {
        return await _yt.search.getQuerySuggestions(query);
      } catch (_) {
        return const [];
      }
    }
  }

  List<String> _parseSuggestions(String body) {
    final trimmed = body.trim();
    final start = trimmed.indexOf('[');
    final end = trimmed.lastIndexOf(']');
    if (start < 0 || end <= start) return const [];
    final decoded = jsonDecode(trimmed.substring(start, end + 1));
    if (decoded is! List || decoded.length < 2 || decoded[1] is! List) {
      return const [];
    }
    final suggestions = <String>[];
    for (final item in decoded[1] as List) {
      if (suggestions.length >= 10) break;
      if (item is String && item.trim().isNotEmpty) {
        suggestions.add(item.trim());
      } else if (item is List && item.isNotEmpty && item.first is String) {
        final text = (item.first as String).trim();
        if (text.isNotEmpty) suggestions.add(text);
      }
    }
    return suggestions;
  }

  /// Videos and Shorts taken from the device's recent search queries.
  Future<HomeFeed> feedForQueries(List<String> queries) async {
    final pending = <Future<YouTubeSearchPage>>[];
    for (final query in queries) {
      final trimmed = query.trim();
      if (trimmed.isEmpty) continue;
      pending.add(searchYouTube(trimmed, const SearchFilterOptions()));
    }
    if (pending.isEmpty) return const HomeFeed(videos: []);
    final pages = await Future.wait(pending);
    final videos = <VideoModel>[];
    final shorts = <ShortVideoModel>[];
    final seen = <String>{};
    for (final page in pages) {
      for (final hit in page.hits) {
        final video = hit.video;
        if (video == null || !seen.add(video.id)) continue;
        if (hit.kind == SearchHitKind.shorts) {
          if (shorts.length < 12) shorts.add(ShortVideoModel.fromVideo(video));
        } else if (hit.kind == SearchHitKind.video && videos.length < 24) {
          videos.add(video);
        }
      }
    }
    return HomeFeed(videos: videos, shorts: shorts);
  }

  Future<List<String>> history() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getStringList(_historyKey) ?? const [];
    } catch (error) {
      debugPrint('Search history unavailable: $error');
      return const [];
    }
  }

  Future<List<String>> addHistory(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return history();
    final items = [...await history()]
      ..removeWhere((item) => item.toLowerCase() == trimmed.toLowerCase());
    items.insert(0, trimmed);
    final capped = items.length > _historyLimit
        ? items.sublist(0, _historyLimit)
        : items;
    await _writeHistory(capped);
    return capped;
  }

  Future<List<String>> removeHistory(String query) async {
    final items = [...await history()]
      ..removeWhere((item) => item.toLowerCase() == query.toLowerCase());
    await _writeHistory(items);
    return items;
  }

  Future<List<String>> clearHistory() async {
    await _writeHistory(const []);
    return const [];
  }

  Future<void> _writeHistory(List<String> items) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_historyKey, items);
    } catch (error) {
      debugPrint('Search history write skipped: $error');
    }
  }

  /// InnerTube search with filter `params`, then a filtered explode fallback.
  Future<YouTubeSearchPage> searchYouTube(
    String query,
    SearchFilterOptions filters, {
    String? continuationToken,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const YouTubeSearchPage(hits: []);
    if (continuationToken == _fallbackToken) {
      return _fallbackPageNext(trimmed, filters);
    }
    final innertube = _innertube;
    if (innertube != null && continuationToken != null) {
      try {
        final page = await innertube.search(
          query: trimmed,
          continuation: continuationToken,
        );
        final hits = _hitsFromInnertube(page);
        if (hits.isNotEmpty || page.continuation != null) {
          return YouTubeSearchPage(hits: hits, continuation: page.continuation);
        }
      } catch (error) {
        debugPrint('Search continuation failed: $error');
      }
    }
    if (innertube != null && continuationToken == null) {
      try {
        final page = await innertube.search(
          query: trimmed,
          params: filters.params,
        );
        final hits = _hitsFromInnertube(page);
        if (hits.isNotEmpty) {
          _fallbackPage = null;
          _fallbackKey = null;
          return YouTubeSearchPage(hits: hits, continuation: page.continuation);
        }
      } catch (error) {
        debugPrint('InnerTube search failed: $error');
      }
    }
    return _fallbackFirst(trimmed, filters);
  }

  List<SearchHit> _hitsFromInnertube(InnertubeSearchPage page) {
    return [
      for (final video in page.videos) SearchHit.video(video),
      for (final short in page.shorts) SearchHit.shorts(short),
      for (final channel in page.channels) SearchHit.channel(channel),
      for (final playlist in page.playlists) SearchHit.playlist(playlist),
    ];
  }

  Future<YouTubeSearchPage> _fallbackFirst(
    String query,
    SearchFilterOptions filters,
  ) async {
    final page = await _yt.search.searchContent(
      query,
      filter: _explodeFilter(filters),
    );
    _fallbackPage = page;
    _fallbackKey = '$query|${filters.signature}';
    return _pageFromExplode(page, filters);
  }

  Future<YouTubeSearchPage> _fallbackPageNext(
    String query,
    SearchFilterOptions filters,
  ) async {
    final key = '$query|${filters.signature}';
    final current = _fallbackPage;
    if (current == null || _fallbackKey != key) {
      return _fallbackFirst(query, filters);
    }
    final next = await current.nextPage();
    if (next == null || next.isEmpty) {
      _fallbackPage = null;
      return const YouTubeSearchPage(hits: []);
    }
    _fallbackPage = next;
    return _pageFromExplode(next, filters);
  }

  YouTubeSearchPage _pageFromExplode(
    SearchList page,
    SearchFilterOptions filters,
  ) {
    final raw = [for (final result in page) ?_map(result)];
    final filtered = _locallyFilter(raw, filters);
    final hits = filtered.isEmpty ? raw : filtered;
    _sortHits(hits, filters.sort);
    return YouTubeSearchPage(
      hits: hits,
      continuation: hits.isEmpty ? null : _fallbackToken,
    );
  }

  SearchFilter _explodeFilter(SearchFilterOptions filters) {
    switch (filters.type) {
      case SearchTypeFilter.video:
      case SearchTypeFilter.shorts:
        return TypeFilters.video;
      case SearchTypeFilter.channel:
        return TypeFilters.channel;
      case SearchTypeFilter.playlist:
        return TypeFilters.playlist;
      case SearchTypeFilter.all:
        break;
    }
    if (filters.features.contains(SearchFeature.live)) {
      return FeatureFilters.live;
    }
    if (filters.features.contains(SearchFeature.fourK)) {
      return FeatureFilters.v4k;
    }
    if (filters.features.contains(SearchFeature.hd)) {
      return FeatureFilters.hd;
    }
    if (filters.features.contains(SearchFeature.subtitles)) {
      return FeatureFilters.subTitles;
    }
    switch (filters.uploadDate) {
      case SearchUploadDate.lastHour:
        return UploadDateFilter.lastHour;
      case SearchUploadDate.today:
        return UploadDateFilter.today;
      case SearchUploadDate.week:
        return UploadDateFilter.lastWeek;
      case SearchUploadDate.month:
        return UploadDateFilter.lastMonth;
      case SearchUploadDate.year:
        return UploadDateFilter.lastYear;
      case SearchUploadDate.any:
        break;
    }
    switch (filters.duration) {
      case SearchDuration.underFour:
        return DurationFilters.short;
      case SearchDuration.overTwenty:
        return DurationFilters.long;
      case SearchDuration.fourToTwenty:
      case SearchDuration.any:
        break;
    }
    switch (filters.sort) {
      case SearchSort.uploadDate:
        return SortFilters.uploadDate;
      case SearchSort.viewCount:
        return SortFilters.viewCount;
      case SearchSort.rating:
        return SortFilters.rating;
      case SearchSort.relevance:
        break;
    }
    return const SearchFilter('');
  }

  List<SearchHit> _locallyFilter(
    List<SearchHit> hits,
    SearchFilterOptions filters,
  ) {
    return [
      for (final hit in hits)
        if (_keepHit(hit, filters)) hit,
    ];
  }

  bool _keepHit(SearchHit hit, SearchFilterOptions filters) {
    switch (filters.type) {
      case SearchTypeFilter.channel:
        return hit.kind == SearchHitKind.channel;
      case SearchTypeFilter.playlist:
        return hit.kind == SearchHitKind.playlist;
      case SearchTypeFilter.shorts:
        final duration = hit.video?.duration;
        return hit.video != null &&
            duration != null &&
            duration.inSeconds > 0 &&
            duration.inSeconds <= 60;
      case SearchTypeFilter.video:
        if (hit.kind != SearchHitKind.video) return false;
        break;
      case SearchTypeFilter.all:
        break;
    }
    final video = hit.video;
    if (video == null) return filters.type == SearchTypeFilter.all;
    if (!_durationMatches(video.duration, filters.duration)) return false;
    if (!_dateMatches(video.publishedLabel, filters.uploadDate)) return false;
    if (filters.features.contains(SearchFeature.live) && !video.isLive) {
      return false;
    }
    return true;
  }

  bool _durationMatches(Duration? duration, SearchDuration filter) {
    if (filter == SearchDuration.any || duration == null) return true;
    final seconds = duration.inSeconds;
    return switch (filter) {
      SearchDuration.underFour => seconds < 4 * 60,
      SearchDuration.fourToTwenty => seconds >= 4 * 60 && seconds <= 20 * 60,
      SearchDuration.overTwenty => seconds > 20 * 60,
      SearchDuration.any => true,
    };
  }

  bool _dateMatches(String label, SearchUploadDate filter) {
    if (filter == SearchUploadDate.any || label.trim().isEmpty) return true;
    final age = _relativeAge(label.toLowerCase());
    if (age == null) return true;
    return switch (filter) {
      SearchUploadDate.lastHour => age <= const Duration(hours: 1),
      SearchUploadDate.today => age <= const Duration(days: 1),
      SearchUploadDate.week => age <= const Duration(days: 7),
      SearchUploadDate.month => age <= const Duration(days: 31),
      SearchUploadDate.year => age <= const Duration(days: 366),
      SearchUploadDate.any => true,
    };
  }

  Duration? _relativeAge(String label) {
    final match = RegExp(r'(\d+)').firstMatch(label);
    final count = int.tryParse(match?.group(1) ?? '') ?? 1;
    if (label.contains('second') || label.contains('minute')) {
      return Duration(minutes: label.contains('second') ? 0 : count);
    }
    if (label.contains('hour')) return Duration(hours: count);
    if (label.contains('day') || label.contains('today')) {
      return Duration(days: label.contains('today') ? 0 : count);
    }
    if (label.contains('week')) return Duration(days: 7 * count);
    if (label.contains('month')) return Duration(days: 30 * count);
    if (label.contains('year')) return Duration(days: 365 * count);
    return null;
  }

  void _sortHits(List<SearchHit> hits, SearchSort sort) {
    switch (sort) {
      case SearchSort.viewCount:
        hits.sort(
          (a, b) =>
              (b.video?.viewCount ?? -1).compareTo(a.video?.viewCount ?? -1),
        );
      case SearchSort.rating:
        hits.sort(
          (a, b) =>
              (b.video?.likeCount ?? -1).compareTo(a.video?.likeCount ?? -1),
        );
      case SearchSort.uploadDate:
      case SearchSort.relevance:
        break;
    }
  }

  Future<List<VideoModel>> videosFor(String query, {bool live = false}) async {
    final page = await _yt.search.search(
      query,
      filter: live ? FeatureFilters.live : TypeFilters.video,
    );
    return page.take(24).map(mapVideo).toList();
  }

  Future<List<SearchHit>> search(
    String query, {
    SearchOptions options = const SearchOptions(),
  }) async {
    final page = await _yt.search.searchContent(
      query.trim(),
      filter: options.filter,
    );
    return [for (final result in page.take(24)) ?_map(result)];
  }

  Future<ChannelDetails> channel(String id) async {
    final innertube = _innertube;
    if (innertube != null) {
      try {
        final browse = await innertube.channelBrowse(id);
        if (browse.videos.isNotEmpty || browse.title.isNotEmpty) {
          return ChannelDetails(
            channel: ChannelModel(
              id: id,
              title: browse.title.isEmpty ? id : browse.title,
              handle: browse.handle,
              avatarUrl: browse.avatarUrl,
            ),
            uploads: browse.videos,
            subscribed: browse.subscribed,
          );
        }
      } catch (error) {
        debugPrint('Channel page skipped: $error');
      }
    }
    final channelFuture = _yt.channels.get(id);
    final aboutFuture = _yt.channels.getAboutPage(id);
    final uploadsFuture = _yt.channels.getUploadsFromPage(id);
    final browseFuture =
        _innertube?.channelBrowse(id) ?? Future.value(const ChannelBrowse());
    final channel = mapChannel(await channelFuture);
    ChannelAbout? about;
    try {
      about = await aboutFuture;
    } catch (error) {
      debugPrint('Channel about unavailable: $error');
    }
    final uploads = await uploadsFuture;
    final browse = await browseFuture;
    return ChannelDetails(
      channel: channel.copyWith(
        description: about?.description ?? '',
        handle: browse.handle,
      ),
      uploads: uploads.take(30).map(mapVideo).toList(),
      viewCount: about?.viewCount,
      joinDate: about?.joinDate ?? '',
      country: about?.country ?? '',
      subscribed: browse.subscribed,
      links: [
        for (final link in about?.channelLinks ?? const <ChannelLink>[])
          link.title.isEmpty ? link.url.toString() : link.title,
      ],
    );
  }

  Future<List<VideoModel>> channelUploads(
    String id, {
    required bool popular,
  }) async {
    if (!popular) {
      final browse = await _innertube?.channelBrowse(id);
      if (browse != null && browse.videos.isNotEmpty) return browse.videos;
    }
    final page = await _yt.channels.getUploadsFromPage(
      id,
      videoSorting: popular ? VideoSorting.popularity : VideoSorting.newest,
    );
    return page.take(30).map(mapVideo).toList();
  }

  Future<List<VideoModel>> channelShorts(String id) async {
    final browse = await _innertube?.channelBrowse(id);
    if (browse != null && browse.shorts.isNotEmpty) {
      return [for (final short in browse.shorts) short.toVideo()];
    }
    final page = await _yt.channels.getUploadsFromPage(
      id,
      videoType: VideoType.shorts,
    );
    return page.take(30).map(mapVideo).toList();
  }

  Future<PlaylistDetails> playlist(String id) async {
    final innertube = _innertube;
    final raw = id.startsWith('VL') && id.length > 2 ? id.substring(2) : id;
    if (innertube != null) {
      try {
        final browseId = raw.startsWith('VL') ? raw : 'VL$raw';
        final page = await innertube.browse(browseId: browseId);
        if (page.videos.isNotEmpty) {
          return PlaylistDetails(
            playlist: PlaylistModel(
              id: raw,
              title: page.title.isEmpty ? 'Playlist' : page.title,
              author: page.videos.first.author,
              thumbnailUrl: page.videos.first.thumbnailUrl,
              videoCount: page.videos.length,
            ),
            videos: page.videos,
          );
        }
      } catch (error) {
        debugPrint('Playlist page skipped: $error');
      }
    }
    final playlist = mapPlaylist(await _yt.playlists.get(raw));
    final videos = await _yt.playlists.getVideos(raw).take(100).toList();
    return PlaylistDetails(
      playlist: playlist,
      videos: videos.map(mapVideo).toList(),
    );
  }

  SearchHit? _map(SearchResult result) {
    if (result is SearchVideo) {
      final thumbs = result.thumbnails;
      return SearchHit.video(
        VideoModel(
          id: result.id.value,
          title: result.title,
          author: result.author,
          channelId: result.channelId,
          description: result.description,
          thumbnailUrl: thumbs.isEmpty ? '' : thumbs.last.url.toString(),
          duration: _parseDuration(result.duration),
          viewCount: result.viewCount,
          publishedLabel: result.uploadDate ?? '',
          isLive: result.isLive,
        ),
      );
    }
    if (result is SearchChannel) {
      final thumbs = result.thumbnails;
      return SearchHit.channel(
        ChannelModel(
          id: result.id.value,
          title: result.name,
          description: result.description,
          avatarUrl: thumbs.isEmpty ? '' : thumbs.last.url.toString(),
        ),
      );
    }
    if (result is SearchPlaylist) {
      final thumbs = result.thumbnails;
      return SearchHit.playlist(
        PlaylistModel(
          id: result.id.value,
          title: result.title,
          thumbnailUrl: thumbs.isEmpty ? '' : thumbs.last.url.toString(),
          videoCount: result.videoCount,
        ),
      );
    }
    return null;
  }

  Duration? _parseDuration(String raw) {
    final parts = raw.split(':');
    if (parts.any((part) => int.tryParse(part) == null)) return null;
    final numbers = parts.map(int.parse).toList();
    if (numbers.length == 3) {
      return Duration(
        hours: numbers[0],
        minutes: numbers[1],
        seconds: numbers[2],
      );
    }
    if (numbers.length == 2) {
      return Duration(minutes: numbers[0], seconds: numbers[1]);
    }
    if (numbers.length == 1) return Duration(seconds: numbers[0]);
    return null;
  }
}
