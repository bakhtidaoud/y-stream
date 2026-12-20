import 'package:material_ui/material_ui.dart';

import '../../controllers/network_controller.dart';
import '../../core/app_nav.dart';
import '../../core/app_scope.dart';
import '../../core/constants.dart';
import '../../core/getx.dart';
import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../../models/feed_chip_model.dart';
import '../../services/auth_service.dart';
import '../../models/short_video_model.dart';
import '../../models/video_model.dart';
import '../playback.dart';
import '../widgets/empty_state.dart';
import '../widgets/modern_chips_bar.dart';
import '../widgets/video_card.dart';
import 'account_screen.dart';
import 'auth_webview_screen.dart';
import 'channel_screen.dart';
import 'local_music_screen.dart';
import 'main_navigation_scaffold.dart';
import 'search_screen.dart';
import 'shorts_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final List<VideoModel> _videos = [];
  final List<ShortVideoModel> _shorts = [];
  final ScrollController _scroll = ScrollController();
  List<FeedChipModel> _chips = AppCatalog.feedChips;
  var _chipsFromAccount = false;
  String? _language;
  String _chip = 'all';
  String? _continuation;
  List<String> _historyLeft = const <String>[];
  var _loading = true;
  var _loadingMore = false;
  var _prompt = false;
  String? _error;
  bool? _signedIn;
  AuthService? _auth;
  Worker? _networkWorker;
  int _loadTicket = 0;
  static const _historyToken = 'ystream.history';

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
    _networkWorker = ever<bool>(Get.find<NetworkController>().online, (online) {
      if (!mounted) return;
      if (online) {
        _load();
      } else {
        setState(() {
          _loading = false;
          _prompt = false;
          _error = context.tr('noInternetDot');
        });
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = YStreamScope.of(context).auth;
    if (!identical(_auth, auth)) {
      _auth?.removeListener(_onAuth);
      _auth = auth..addListener(_onAuth);
    }
    final language = YStreamScope.of(context).settings.languageCode;
    if (_language == language) return;
    final previous = _language;
    _language = language;
    final signedIn = YStreamScope.of(context).auth.isSignedIn;
    if (signedIn) {
      if (!_chipsFromAccount) _chips = [_accountAllChip(context)];
    } else if (!_chipsFromAccount) {
      _chips = _catalogChips(context);
    }
    if (previous == null) return;
    if (signedIn) {
      _chip = 'all';
      _chipsFromAccount = false;
      _chips = [_accountAllChip(context)];
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  FeedChipModel _accountAllChip(BuildContext context) {
    return FeedChipModel(id: 'all', label: context.tr('chipAll'));
  }

  List<FeedChipModel> _catalogChips(BuildContext context) {
    return [
      FeedChipModel(id: 'all', label: context.tr('chipAll')),
      FeedChipModel(
        id: 'music',
        label: context.tr('chipMusic'),
        query: 'music',
      ),
      FeedChipModel(
        id: 'live',
        label: context.tr('chipLive'),
        query: 'live',
        live: true,
      ),
      FeedChipModel(
        id: 'gaming',
        label: context.tr('chipGaming'),
        query: 'gaming',
      ),
      FeedChipModel(id: 'news', label: context.tr('chipNews'), query: 'news'),
      FeedChipModel(
        id: 'podcasts',
        label: context.tr('chipPodcasts'),
        query: 'podcasts',
      ),
    ];
  }

  @override
  void dispose() {
    _networkWorker?.dispose();
    _auth?.removeListener(_onAuth);
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onAuth() {
    final signedIn = _auth?.isSignedIn ?? false;
    if (_signedIn == signedIn) return;
    _signedIn = signedIn;
    if (!mounted) return;
    _chip = 'all';
    _chipsFromAccount = false;
    _chips = signedIn ? [_accountAllChip(context)] : _catalogChips(context);
    _load();
  }

  void _onScroll() {
    if (!_scroll.hasClients || _loading || _loadingMore) return;
    final position = _scroll.position;
    if (position.pixels < position.maxScrollExtent - 640) return;
    _loadMore();
  }

  FeedChipModel _selectedChip() {
    for (final chip in _chips) {
      if (chip.id == _chip) return chip;
    }
    return _chips.first;
  }

  Future<void> _load() async {
    final ticket = ++_loadTicket;
    final online = await Get.find<NetworkController>().checkConnection();
    if (!mounted || ticket != _loadTicket) return;
    if (!online) {
      setState(() {
        _loading = false;
        _prompt = false;
        _error = context.tr('noInternetDot');
      });
      return;
    }
    final services = YStreamScope.of(context);
    final chip = _selectedChip();
    final signedIn = services.auth.isSignedIn;
    _signedIn = signedIn;
    if (chip.id == 'all' && !signedIn) {
      final history = await services.search.history();
      if (!mounted || ticket != _loadTicket) return;
      if (history.isEmpty) {
        setState(() {
          _videos.clear();
          _shorts.clear();
          _historyLeft = const <String>[];
          _continuation = null;
          _prompt = true;
          _loading = false;
          _error = null;
        });
        return;
      }
    }
    if (chip.id == 'all' && signedIn && _videos.isEmpty) {
      final cached = await services.cache.readHome();
      if (!mounted || ticket != _loadTicket) return;
      if (cached != null && _videos.isEmpty) {
        setState(() {
          _videos.addAll(cached.videos);
          _shorts.addAll(cached.shorts);
          _prompt = false;
          _loading = false;
        });
      }
    }
    if (!mounted || ticket != _loadTicket) return;
    setState(() {
      _loading = _videos.isEmpty;
      _error = null;
      _prompt = false;
      _continuation = null;
    });
    try {
      final result = await _fetch(services, chip);
      if (!mounted || ticket != _loadTicket) return;
      setState(() {
        if (signedIn && chip.id == 'all' && result.chips.isNotEmpty) {
          _chips = result.chips;
          _chipsFromAccount = true;
        } else if (!signedIn && !_chipsFromAccount) {
          _chips = _catalogChips(context);
        }
        _videos
          ..clear()
          ..addAll(result.videos);
        _shorts
          ..clear()
          ..addAll(result.shorts);
        _historyLeft = result.historyLeft;
        _continuation = result.continuation;
        _prompt = result.prompt;
        _loading = false;
      });
      if (signedIn && chip.id == 'all' && result.videos.isNotEmpty) {
        await services.cache.writeHome(result.videos, result.shorts);
      }
    } catch (error) {
      if (!mounted || ticket != _loadTicket) return;
      setState(() {
        _loading = false;
        _prompt = false;
        _error = AppFormat.friendlyError(error);
      });
      if (_videos.isNotEmpty) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(_error!)));
      }
    }
  }

  Future<void> _loadMore() async {
    final token = _continuation;
    if (token == null || _loading || _loadingMore) return;
    if (token == _historyToken) {
      await _loadMoreHistory();
      return;
    }
    setState(() => _loadingMore = true);
    try {
      final feed = await YStreamScope.of(context).innertube
          .fetchHomeFeed(continuationToken: token);
      if (!mounted) return;
      setState(() {
        if (feed.videos.isEmpty) {
          _continuation = null;
        } else {
          final seen = _videos.map((video) => video.id).toSet();
          for (final video in feed.videos) {
            if (seen.add(video.id)) _videos.add(video);
          }
          final seenShorts = _shorts.map((video) => video.id).toSet();
          for (final short in feed.shorts) {
            if (seenShorts.add(short.id)) _shorts.add(short);
          }
          _continuation = feed.continuation;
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

  Future<void> _loadMoreHistory() async {
    final next = _historyLeft.take(3).toList();
    if (next.isEmpty) {
      setState(() => _continuation = null);
      return;
    }
    setState(() => _loadingMore = true);
    try {
      final feed = await YStreamScope.of(context).search.feedForQueries(next);
      if (!mounted) return;
      setState(() {
        _historyLeft = _historyLeft.skip(3).toList();
        final seen = _videos.map((video) => video.id).toSet();
        for (final video in feed.videos) {
          if (seen.add(video.id)) _videos.add(video);
        }
        final seenShorts = _shorts.map((video) => video.id).toSet();
        for (final short in feed.shorts) {
          if (seenShorts.add(short.id)) _shorts.add(short);
        }
        _continuation = _historyLeft.isEmpty ? null : _historyToken;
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

  Future<
    ({
      List<VideoModel> videos,
      List<ShortVideoModel> shorts,
      List<FeedChipModel> chips,
      String? continuation,
      bool prompt,
      List<String> historyLeft,
    })
  >
  _fetch(YStreamServices services, FeedChipModel chip) async {
    if (chip.id == 'all' && services.auth.isSignedIn) {
      final feed = await services.innertube.fetchHomeFeed();
      final shorts = await _signedInShorts(services, feed.shorts);
      final videos = feed.videos.isNotEmpty
          ? feed.videos
          : await services.search.videosFor('popular');
      return (
        videos: videos,
        shorts: shorts,
        chips: feed.chips,
        continuation: feed.videos.isNotEmpty ? feed.continuation : null,
        prompt: false,
        historyLeft: const <String>[],
      );
    }
    if (chip.id == 'all') {
      final queries = await services.search.history();
      if (queries.isEmpty) {
        return (
          videos: const <VideoModel>[],
          shorts: const <ShortVideoModel>[],
          chips: _chips,
          continuation: null,
          prompt: true,
          historyLeft: const <String>[],
        );
      }
      final first = queries.take(3).toList();
      final left = queries.skip(3).toList();
      final feed = await services.search.feedForQueries(first);
      return (
        videos: feed.videos,
        shorts: feed.shorts,
        chips: _chips,
        continuation: left.isEmpty ? null : _historyToken,
        prompt: false,
        historyLeft: left,
      );
    }
    final params = chip.params;
    final token = chip.continuationToken;
    final filtered =
        (params != null && params.isNotEmpty) ||
        (token != null && token.isNotEmpty);
    if (filtered) {
      final feed = await services.innertube.fetchHomeFeed(
        params: params,
        continuationToken: token,
      );
      final videos = feed.videos.isNotEmpty
          ? feed.videos
          : await services.search.videosFor(
              chip.query ?? 'popular',
              live: chip.live,
            );
      return (
        videos: videos,
        shorts: const <ShortVideoModel>[],
        chips: feed.chips,
        continuation: feed.videos.isNotEmpty ? feed.continuation : null,
        prompt: false,
        historyLeft: const <String>[],
      );
    }
    final videos = await services.search.videosFor(
      chip.query ?? chip.label,
      live: chip.live,
    );
    return (
      videos: videos,
      shorts: const <ShortVideoModel>[],
      chips: _chips,
      continuation: null,
      prompt: false,
      historyLeft: const <String>[],
    );
  }

  Future<List<ShortVideoModel>> _signedInShorts(
    YStreamServices services,
    List<ShortVideoModel> fromHome,
  ) async {
    if (fromHome.length >= 8) return fromHome;
    try {
      final shelf = await services.innertube.shortsFeed();
      return _mergeShorts(fromHome, shelf.shorts);
    } catch (error) {
      debugPrint('Shorts shelf skipped: $error');
      return fromHome;
    }
  }

  List<ShortVideoModel> _mergeShorts(
    List<ShortVideoModel> first,
    List<ShortVideoModel> second,
  ) {
    final merged = <ShortVideoModel>[];
    final seen = <String>{};
    for (final item in [...first, ...second]) {
      if (seen.add(item.id) && merged.length < 12) merged.add(item);
    }
    return merged;
  }

  void _selectChip(FeedChipModel chip) {
    if (chip.id == _chip) return;
    setState(() {
      _chip = chip.id;
      _videos.clear();
      _shorts.clear();
      _continuation = null;
      _error = null;
    });
    _load();
  }

  void _openChannel(VideoModel video) {
    if (video.channelId.isEmpty) return;
    AppNav.to(
      ChannelScreen(channelId: video.channelId, title: video.author),
    );
  }

  void _openSearch() {
    AppNav.to(const SearchScreen())?.then((_) {
      if (!mounted) return;
      if (!YStreamScope.of(context).auth.isSignedIn) _load();
    });
  }

  void _openShorts({List<ShortVideoModel>? items, int index = 0}) {
    AppNav.to(ShortsScreen(items: items ?? const [], initialIndex: index));
  }

  void _openProfile() {
    final auth = YStreamScope.of(context).auth;
    AppNav.to(
      auth.isSignedIn ? const AccountScreen() : const AuthWebViewScreen(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final showSkeleton = _loading && _videos.isEmpty;
    return RefreshIndicator(
      color: AppColors.cyan,
      backgroundColor: AppColors.surface,
      onRefresh: _load,
      child: CustomScrollView(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverAppBar(
            pinned: true,
            backgroundColor: AppColors.background,
            surfaceTintColor: Colors.transparent,
            leading: IconButton(
              tooltip: context.tr('menu'),
              onPressed: () => Scaffold.of(context).openDrawer(),
              icon: const Icon(Icons.menu_rounded),
            ),
            title: const YStreamWordmark(size: 18),
            actions: [
              _ProfileButton(onPressed: _openProfile),
              const SizedBox(width: 8),
            ],
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(52),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Material(
                  color: const Color(0xFF272727),
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    onTap: _openSearch,
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.search_rounded,
                            color: AppColors.textMuted,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Text(
                            context.tr('search'),
                            style: const TextStyle(
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (!_prompt)
            SliverPersistentHeader(
              pinned: true,
              delegate: _ChipsHeader(
                child: ModernChipsBar(
                  chips: _chips,
                  selectedId: _chip,
                  onSelected: _selectChip,
                ),
              ),
            ),
          if (_prompt)
            SliverFillRemaining(
              hasScrollBody: false,
              child: _HomeWelcome(
                onSignIn: _openProfile,
                onSearch: _openSearch,
              ),
            )
          else if (showSkeleton)
            const SliverToBoxAdapter(child: _FeedSkeleton())
          else if (_error != null && _videos.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: ystreamLooksOffline(_error!)
                  ? _OfflineHome(
                      onOpenSettings: () => Get.find<NetworkController>()
                          .openInternetSettings(),
                      onOpenLocalMusic: () =>
                          AppNav.to(const LocalMusicScreen()),
                      onRetry: _load,
                    )
                  : YStreamEmpty(
                      icon: Icons.error_outline_rounded,
                      title: context.tr('feedFailed'),
                      message: _error!,
                      actionLabel: context.tr('tryAgain'),
                      onAction: _load,
                    ),
            )
          else if (_videos.isEmpty && _shorts.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: YStreamEmpty(
                icon: Icons.movie_outlined,
                title: context.tr('nothingHere'),
                message: context.tr('nothingHereHint'),
                actionLabel: context.tr('refresh'),
                onAction: _load,
              ),
            )
          else ...[
            if (_chip == 'all' && _signedIn == false && _videos.isNotEmpty)
              const SliverToBoxAdapter(child: _HistoryBanner()),
            if (_chip == 'all' && _shorts.isNotEmpty)
              SliverToBoxAdapter(
                child: _ShortsShelf(
                  items: _shorts,
                  onOpen: (index) => _openShorts(items: _shorts, index: index),
                  onSeeAll: () => MainNavigationScaffold.select(
                    context,
                    MainNavigationScaffold.shorts,
                  ),
                ),
              ),
            SliverList.builder(
              itemCount: _videos.length + (_loadingMore ? 1 : 0),
              itemBuilder: (context, index) {
                if (index >= _videos.length) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Center(
                      child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  );
                }
                final video = _videos[index];
                return VideoCard(
                  video: video,
                  onTap: () => openPlayback(context, video),
                  onChannel: () => _openChannel(video),
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _HistoryBanner extends StatelessWidget {
  const _HistoryBanner();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Text(
        context.tr('fromSearches'),
        style: const TextStyle(
          color: AppColors.textSecondary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _OfflineHome extends StatelessWidget {
  const _OfflineHome({
    required this.onOpenSettings,
    required this.onOpenLocalMusic,
    required this.onRetry,
  });

  final VoidCallback onOpenSettings;
  final VoidCallback onOpenLocalMusic;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(22, 28, 22, 22),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: AppColors.border),
            boxShadow: const [
              BoxShadow(
                color: Color(0x66FF2A3A),
                blurRadius: 36,
                spreadRadius: -18,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: AppColors.border),
                ),
                child: const Icon(
                  Icons.wifi_off_rounded,
                  color: AppColors.crimson,
                  size: 32,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                context.tr('offline'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              Text(
                context.tr('offlineBrowse'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 22),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.crimson,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(46),
                ),
                onPressed: onOpenSettings,
                child: Text(context.tr('openInternetSettings')),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.cyan,
                  side: const BorderSide(color: AppColors.cyan),
                  minimumSize: const Size.fromHeight(46),
                ),
                onPressed: onOpenLocalMusic,
                child: Text(context.tr('openLocalMusic')),
              ),
              TextButton(
                onPressed: onRetry,
                child: Text(context.tr('tryAgain')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HomeWelcome extends StatelessWidget {
  const _HomeWelcome({required this.onSignIn, required this.onSearch});

  final VoidCallback onSignIn;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(22, 28, 22, 22),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: AppColors.border),
            boxShadow: const [
              BoxShadow(
                color: Color(0x6600E5FF),
                blurRadius: 36,
                spreadRadius: -18,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: AppColors.border),
                ),
                child: const Icon(
                  Icons.auto_awesome_rounded,
                  color: AppColors.cyan,
                  size: 32,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                context.tr('homeWaiting'),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              Text(
                context.tr('homeWaitingHint'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 22),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.crimson,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(46),
                ),
                onPressed: onSignIn,
                child: Text(context.tr('signIn')),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.cyan,
                  side: const BorderSide(color: AppColors.cyan),
                  minimumSize: const Size.fromHeight(46),
                ),
                onPressed: onSearch,
                child: Text(context.tr('search')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShortsShelf extends StatelessWidget {
  const _ShortsShelf({
    required this.items,
    required this.onOpen,
    required this.onSeeAll,
  });

  final List<ShortVideoModel> items;
  final ValueChanged<int> onOpen;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
            child: Row(
              children: [
                Text(
                  context.tr('shorts'),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                TextButton(
                  onPressed: onSeeAll,
                  child: Text(context.tr('seeAll')),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 196,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: items.length,
              separatorBuilder: (context, index) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final item = items[index];
                return SizedBox(
                  width: 112,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => onOpen(index),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          YStreamImage(url: item.thumbnailUrl),
                          const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Color(0x00000000), Color(0xE60F0F13)],
                              ),
                            ),
                          ),
                          Positioned(
                            left: 8,
                            right: 8,
                            bottom: 8,
                            child: Text(
                              item.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileButton extends StatelessWidget {
  const _ProfileButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return GetBuilder<AuthService>(
      builder: (auth) {
        final url = auth.profile.avatarUrl;
        final hasPhoto = auth.isSignedIn && url != null && url.isNotEmpty;
        return IconButton(
          tooltip: auth.isSignedIn
              ? auth.profile.displayName
              : context.tr('signIn'),
          onPressed: onPressed,
          icon: CircleAvatar(
            radius: 14,
            backgroundColor: AppColors.surfaceRaised,
            backgroundImage: hasPhoto ? NetworkImage(url) : null,
            child: hasPhoto
                ? null
                : const Icon(
                    Icons.person_rounded,
                    size: 16,
                    color: AppColors.cyan,
                  ),
          ),
        );
      },
    );
  }
}

class _ChipsHeader extends SliverPersistentHeaderDelegate {
  _ChipsHeader({required this.child});

  final Widget child;

  @override
  double get minExtent => 48;

  @override
  double get maxExtent => 48;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return ColoredBox(
      color: AppColors.background,
      child: SizedBox.expand(child: child),
    );
  }

  @override
  bool shouldRebuild(_ChipsHeader oldDelegate) => oldDelegate.child != child;
}

class _FeedSkeleton extends StatefulWidget {
  const _FeedSkeleton();

  @override
  State<_FeedSkeleton> createState() => _FeedSkeletonState();
}

class _FeedSkeletonState extends State<_FeedSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shimmer;

  @override
  void initState() {
    super.initState();
    _shimmer = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat();
  }

  @override
  void dispose() {
    _shimmer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _shimmer,
      builder: (context, child) {
        final slide = _shimmer.value * 2 - 1;
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (bounds) {
            return LinearGradient(
              begin: Alignment(slide - 1, 0),
              end: Alignment(slide + 1, 0),
              colors: const [
                Color(0xFF16161E),
                Color(0xFF3A3A46),
                Color(0xFF16161E),
              ],
            ).createShader(bounds);
          },
          child: child,
        );
      },
      child: const Padding(
        padding: EdgeInsets.fromLTRB(12, 8, 12, 24),
        child: Column(
          children: [
            _SkeletonCard(),
            SizedBox(height: 22),
            _SkeletonCard(),
            SizedBox(height: 22),
            _SkeletonCard(),
          ],
        ),
      ),
    );
  }
}

class _SkeletonCard extends StatelessWidget {
  const _SkeletonCard();

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AspectRatio(
          aspectRatio: 16 / 9,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Color(0xFF1C1C26),
              borderRadius: BorderRadius.all(Radius.circular(14)),
            ),
          ),
        ),
        SizedBox(height: 12),
        Row(
          children: [
            CircleAvatar(radius: 18, backgroundColor: Color(0xFF1C1C26)),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Bone(),
                  SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: _Bone(width: 180),
                  ),
                  SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: _Bone(width: 120),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _Bone extends StatelessWidget {
  const _Bone({this.width});

  final double? width;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: 12,
      decoration: BoxDecoration(
        color: const Color(0xFF1C1C26),
        borderRadius: BorderRadius.circular(6),
      ),
    );
  }
}
