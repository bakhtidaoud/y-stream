import 'package:material_ui/material_ui.dart';

import '../../controllers/network_controller.dart';
import '../../core/app_nav.dart';
import '../../core/app_scope.dart';
import '../../core/constants.dart';
import '../../core/l10n.dart';
import '../../models/channel_model.dart';
import '../../models/playlist_model.dart';
import '../../models/short_video_model.dart';
import '../../models/video_model.dart';
import '../../services/search_service.dart';
import '../playback.dart';
import '../widgets/empty_state.dart';
import '../widgets/search_filter_sheet.dart';
import '../widgets/video_card.dart';
import 'channel_screen.dart';
import 'playlist_screen.dart';
import 'shorts_screen.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, this.initialQuery});

  final String? initialQuery;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _query = TextEditingController();
  final FocusNode _focus = FocusNode();
  final ScrollController _scroll = ScrollController();
  SearchFilterOptions _filters = const SearchFilterOptions();
  List<String> _history = const [];
  List<String> _suggestions = const [];
  List<SearchHit> _hits = const [];
  String? _continuation;
  var _submitted = false;
  var _loading = false;
  var _loadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final initial = widget.initialQuery?.trim();
      if (initial != null && initial.isNotEmpty) {
        _query.text = initial;
        _submit(initial);
      } else {
        _focus.requestFocus();
      }
      _loadHistory();
    });
  }

  @override
  void dispose() {
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    _focus.dispose();
    _query.dispose();
    super.dispose();
  }

  Future<void> _loadHistory() async {
    final items = await YStreamScope.of(context).search.history();
    if (!mounted) return;
    setState(() => _history = items);
  }

  void _onChanged(String value) {
    setState(() {
      _submitted = false;
      _error = null;
    });
    _suggest(value);
  }

  Future<void> _suggest(String value) async {
    final items = await YStreamScope.of(context).search.suggestions(value);
    if (!mounted || value != _query.text || _submitted) return;
    setState(() => _suggestions = items);
  }

  Future<void> _submit([String? raw]) async {
    final query = (raw ?? _query.text).trim();
    if (query.isEmpty) return;
    _query.value = TextEditingValue(
      text: query,
      selection: TextSelection.collapsed(offset: query.length),
    );
    _focus.unfocus();
    setState(() {
      _submitted = true;
      _loading = true;
      _error = null;
      _suggestions = const [];
      _hits = const [];
      _continuation = null;
    });
    if (!await ensureOnline(context)) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = context.tr('noInternetDot');
      });
      return;
    }
    if (!mounted) return;
    final search = YStreamScope.of(context).search;
    final history = await search.addHistory(query);
    if (!mounted) return;
    setState(() => _history = history);
    try {
      final page = await search.searchYouTube(query, _filters);
      if (!mounted) return;
      setState(() {
        _hits = page.hits;
        _continuation = page.continuation;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = AppFormat.friendlyError(error);
      });
    }
  }

  void _onScroll() {
    if (!_submitted || !_scroll.hasClients || _loading || _loadingMore) return;
    final position = _scroll.position;
    if (position.pixels < position.maxScrollExtent - 640) return;
    _loadMore();
  }

  Future<void> _loadMore() async {
    final token = _continuation;
    final query = _query.text.trim();
    if (token == null || query.isEmpty || _loadingMore) return;
    setState(() => _loadingMore = true);
    try {
      final page = await YStreamScope.of(context).search
          .searchYouTube(query, _filters, continuationToken: token);
      if (!mounted) return;
      setState(() {
        if (page.hits.isEmpty) {
          _continuation = null;
        } else {
          _hits = [..._hits, ...page.hits];
          _continuation = page.continuation;
        }
        _loadingMore = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(AppFormat.friendlyError(error))));
    }
  }

  Future<void> _openFilters() async {
    final next = await showSearchFilterSheet(context, _filters);
    if (next == null || !mounted) return;
    setState(() => _filters = next);
    if (_query.text.trim().isNotEmpty) _submit();
  }

  void _clearQuery() {
    _query.clear();
    setState(() {
      _submitted = false;
      _suggestions = const [];
      _hits = const [];
      _continuation = null;
      _error = null;
    });
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 8, 8),
              child: Row(
                children: [
                  IconButton(
                    tooltip: context.tr('back'),
                    onPressed: AppNav.back,
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                  Expanded(child: _field()),
                  IconButton(
                    tooltip: context.tr('filters'),
                    onPressed: _openFilters,
                    icon: Badge(
                      isLabelVisible: !_filters.isDefault,
                      smallSize: 8,
                      backgroundColor: AppColors.crimson,
                      child: const Icon(Icons.tune_rounded),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(child: _body()),
          ],
        ),
      ),
    );
  }

  Widget _field() {
    return TextField(
      controller: _query,
      focusNode: _focus,
      autofocus: true,
      onChanged: _onChanged,
      onSubmitted: _submit,
      textInputAction: TextInputAction.search,
      style: const TextStyle(color: AppColors.textPrimary),
      decoration: InputDecoration(
        hintText: context.tr('searchYoutube'),
        hintStyle: const TextStyle(color: AppColors.textMuted),
        filled: true,
        fillColor: const Color(0xFF272727),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        prefixIcon: const Icon(
          Icons.search_rounded,
          color: AppColors.textMuted,
        ),
        suffixIcon: _query.text.isEmpty
            ? null
            : IconButton(
                tooltip: context.tr('clear'),
                onPressed: _clearQuery,
                icon: const Icon(Icons.close_rounded),
              ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(24),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: AppColors.cyan),
      );
    }
    if (_submitted && _error != null && _hits.isEmpty) {
      final offline = ystreamLooksOffline(_error!);
      return YStreamEmpty(
        icon: offline ? Icons.wifi_off_rounded : Icons.error_outline_rounded,
        title: offline ? context.tr('offline') : context.tr('searchFailed'),
        message: _error!,
        actionLabel: context.tr('tryAgain'),
        onAction: () => _submit(_query.text),
      );
    }
    if (_submitted) {
      if (_hits.isEmpty) {
        return YStreamEmpty(
          icon: Icons.search_off_rounded,
          title: context.tr('noResults'),
          message: context.tr('noResultsHint'),
          actionLabel: context.tr('newSearch'),
          onAction: _clearQuery,
        );
      }
      return ListView.builder(
        controller: _scroll,
        padding: const EdgeInsets.only(top: 8, bottom: 24),
        itemCount: _hits.length + (_loadingMore ? 1 : 0),
        itemBuilder: (context, index) {
          if (index >= _hits.length) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            );
          }
          return _hit(_hits[index]);
        },
      );
    }
    return _compose();
  }

  Widget _compose() {
    final query = _query.text.trim().toLowerCase();
    final history = query.isEmpty
        ? _history
        : _history.where((item) => item.toLowerCase().contains(query)).toList();
    final suggestions = _suggestions
        .where(
          (item) => !history.any(
            (saved) => saved.toLowerCase() == item.toLowerCase(),
          ),
        )
        .toList();
    if (history.isEmpty && suggestions.isEmpty) {
      return YStreamEmpty(
        icon: Icons.history_rounded,
        title: context.tr('noRecentSearches'),
        message: context.tr('noRecentSearchesHint'),
        actionLabel: context.tr('search'),
        onAction: _focus.requestFocus,
      );
    }
    return ListView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        if (history.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    context.tr('recent'),
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _clearHistory,
                  child: Text(context.tr('clearAll')),
                ),
              ],
            ),
          ),
          for (final item in history)
            ListTile(
              leading: const Icon(
                Icons.history_rounded,
                color: AppColors.textMuted,
              ),
              title: Text(item),
              trailing: IconButton(
                tooltip: context.tr('remove'),
                onPressed: () => _removeHistory(item),
                icon: const Icon(Icons.close_rounded, size: 18),
              ),
              onTap: () => _submit(item),
            ),
        ],
        for (final item in suggestions)
          ListTile(
            leading: const Icon(
              Icons.search_rounded,
              color: AppColors.textMuted,
            ),
            title: Text(item),
            trailing: const Icon(
              Icons.north_west_rounded,
              color: AppColors.textMuted,
              size: 18,
            ),
            onTap: () => _submit(item),
          ),
      ],
    );
  }

  Future<void> _removeHistory(String item) async {
    final next = await YStreamScope.of(context).search.removeHistory(item);
    if (!mounted) return;
    setState(() => _history = next);
  }

  Future<void> _clearHistory() async {
    final next = await YStreamScope.of(context).search.clearHistory();
    if (!mounted) return;
    setState(() => _history = next);
  }

  Widget _hit(SearchHit hit) {
    switch (hit.kind) {
      case SearchHitKind.video:
        final video = hit.video!;
        return VideoCard(
          video: video,
          onTap: () => openPlayback(context, video),
          onChannel: () => _openChannel(video.channelId, video.author),
        );
      case SearchHitKind.shorts:
        final video = hit.video!;
        return _ShortRow(video: video, onTap: () => _openShort(video));
      case SearchHitKind.channel:
        return _ChannelRow(
          channel: hit.channel!,
          onTap: () => _openChannel(hit.channel!.id, hit.channel!.title),
        );
      case SearchHitKind.playlist:
        return _PlaylistCard(
          playlist: hit.playlist!,
          onTap: () => AppNav.to(
            PlaylistScreen(
              playlistId: hit.playlist!.id,
              title: hit.playlist!.title,
            ),
          ),
        );
    }
  }

  void _openShort(VideoModel video) {
    final shorts = <ShortVideoModel>[
      for (final hit in _hits)
        if (hit.kind == SearchHitKind.shorts && hit.video != null)
          ShortVideoModel.fromVideo(hit.video!),
    ];
    var index = 0;
    for (var i = 0; i < shorts.length; i++) {
      if (shorts[i].id == video.id) {
        index = i;
        break;
      }
    }
    AppNav.to(ShortsScreen(items: shorts, initialIndex: index));
  }

  void _openChannel(String id, String title) {
    if (id.isEmpty) return;
    AppNav.to(ChannelScreen(channelId: id, title: title));
  }
}

class _ShortRow extends StatelessWidget {
  const _ShortRow({required this.video, required this.onTap});

  final VideoModel video;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          width: 48,
          height: 72,
          child: YStreamImage(url: video.thumbnailUrl),
        ),
      ),
      title: Text(video.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        video.author.isEmpty
            ? context.tr('shorts')
            : '${video.author} · ${context.tr('shorts')}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: AppColors.textSecondary),
      ),
    );
  }
}

class _ChannelRow extends StatelessWidget {
  const _ChannelRow({required this.channel, required this.onTap});

  final ChannelModel channel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final subs = channel.subscriberCount;
    return ListTile(
      onTap: onTap,
      leading: CircleAvatar(
        backgroundColor: AppColors.surfaceRaised,
        backgroundImage: channel.avatarUrl.isEmpty
            ? null
            : NetworkImage(channel.avatarUrl),
        child: channel.avatarUrl.isEmpty
            ? const Icon(Icons.person_rounded, color: AppColors.cyan)
            : null,
      ),
      title: Text(channel.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        subs == null || subs <= 0
            ? context.tr('channel')
            : context.tr('subscribers', {
                'count': AppFormat.compactCount(subs),
              }),
        style: const TextStyle(color: AppColors.textSecondary),
      ),
      trailing: const Icon(
        Icons.chevron_right_rounded,
        color: AppColors.textMuted,
      ),
    );
  }
}

class _PlaylistCard extends StatelessWidget {
  const _PlaylistCard({required this.playlist, required this.onTap});

  final PlaylistModel playlist;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final count = playlist.videoCount;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
      child: Material(
        color: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: AppColors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Row(
            children: [
              SizedBox(
                width: 148,
                height: 84,
                child: YStreamImage(url: playlist.thumbnailUrl),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        playlist.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        count == null
                            ? context.tr('playlist')
                            : context.tr(
                                count == 1 ? 'videoCountOne' : 'videosCount',
                                {'count': '$count'},
                              ),
                        style: const TextStyle(color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
