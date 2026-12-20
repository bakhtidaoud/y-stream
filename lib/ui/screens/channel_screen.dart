import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../controllers/network_controller.dart';
import '../../core/app_nav.dart';
import '../../core/app_scope.dart';
import '../../core/constants.dart';
import '../../core/l10n.dart';
import '../../models/playlist_model.dart';
import '../../models/short_video_model.dart';
import '../../models/video_model.dart';
import '../../services/search_service.dart';
import '../playback.dart';
import '../widgets/video_card.dart';
import 'auth_webview_screen.dart';
import 'playlist_screen.dart';
import 'shorts_screen.dart';

class ChannelScreen extends StatefulWidget {
  const ChannelScreen({super.key, required this.channelId, this.title = ''});

  final String channelId;
  final String title;

  @override
  State<ChannelScreen> createState() => _ChannelScreenState();
}

class _ChannelScreenState extends State<ChannelScreen>
    with TickerProviderStateMixin {
  late final TabController _tabs;
  ChannelDetails? _details;
  List<VideoModel>? _popular;
  List<VideoModel>? _shorts;
  List<PlaylistModel>? _playlists;
  var _loading = true;
  var _popularMode = false;
  var _loadingPopular = false;
  var _loadingShorts = false;
  var _loadingPlaylists = false;
  var _subscribed = false;
  var _subscribeBusy = false;
  String? _error;
  String? _shortsError;
  String? _playlistsError;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 4, vsync: this);
    _tabs.addListener(_onTab);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  @override
  void dispose() {
    _tabs
      ..removeListener(_onTab)
      ..dispose();
    super.dispose();
  }

  void _onTab() {
    if (_tabs.indexIsChanging) return;
    _ensureTab(_tabs.index);
  }

  Future<void> _load() async {
    if (!await ensureOnline(context)) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = context.tr('noInternetDot');
      });
      return;
    }
    if (!mounted) return;
    try {
      final details = await YStreamScope.of(context).search
          .channel(widget.channelId);
      if (!mounted) return;
      setState(() {
        _details = details;
        _subscribed = details.subscribed;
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

  Future<void> _ensureTab(int index) async {
    if (index == 1 && _shorts == null && !_loadingShorts) {
      await _loadShorts();
    } else if (index == 2 && _playlists == null && !_loadingPlaylists) {
      await _loadPlaylists();
    }
  }

  Future<void> _loadPopular() async {
    setState(() => _popularMode = true);
    if (_popular != null || _loadingPopular) return;
    setState(() => _loadingPopular = true);
    try {
      final videos = await YStreamScope.of(context).search
          .channelUploads(widget.channelId, popular: true);
      if (!mounted) return;
      setState(() {
        _popular = videos;
        _loadingPopular = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loadingPopular = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(AppFormat.friendlyError(error))));
    }
  }

  Future<void> _loadShorts() async {
    setState(() => _loadingShorts = true);
    try {
      final videos = await YStreamScope.of(context).search
          .channelShorts(widget.channelId);
      if (!mounted) return;
      setState(() {
        _shorts = videos;
        _loadingShorts = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _shorts = const [];
        _loadingShorts = false;
        _shortsError = AppFormat.friendlyError(error);
      });
    }
  }

  Future<void> _loadPlaylists() async {
    setState(() => _loadingPlaylists = true);
    try {
      final playlists = await YStreamScope.of(context).innertube
          .channelPlaylists(widget.channelId);
      if (!mounted) return;
      setState(() {
        _playlists = playlists;
        _loadingPlaylists = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _playlists = const [];
        _loadingPlaylists = false;
        _playlistsError = AppFormat.friendlyError(error);
      });
    }
  }

  Future<void> _toggleSubscribe() async {
    if (_subscribeBusy) return;
    final services = YStreamScope.of(context);
    if (!services.auth.isSignedIn) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('signInSubscribe')),
          action: SnackBarAction(
            label: context.tr('signIn'),
            onPressed: () {
              AppNav.to(const AuthWebViewScreen());
            },
          ),
        ),
      );
      return;
    }
    final next = !_subscribed;
    await HapticFeedback.selectionClick();
    setState(() {
      _subscribed = next;
      _subscribeBusy = true;
    });
    try {
      await services.innertube.setChannelSubscription(
        widget.channelId,
        subscribe: next,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _subscribed = !next);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(AppFormat.friendlyError(error))));
    } finally {
      if (mounted) setState(() => _subscribeBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final details = _details;
    return Scaffold(
      backgroundColor: AppColors.background,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : details == null
          ? Center(
              child: Text(
                _error ?? context.tr('channelUnavailable'),
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            )
          : NestedScrollView(
              headerSliverBuilder: (context, inner) => [
                SliverAppBar(
                  pinned: true,
                  expandedHeight: 168,
                  backgroundColor: AppColors.background,
                  flexibleSpace: FlexibleSpaceBar(
                    background: Stack(
                      fit: StackFit.expand,
                      children: [
                        YStreamImage(url: details.channel.bannerUrl),
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0x000F0F13), AppColors.background],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SliverToBoxAdapter(child: _identity(details)),
                SliverPersistentHeader(
                  pinned: true,
                  delegate: _TabHeader(
                    TabBar(
                      controller: _tabs,
                      indicatorColor: Colors.white,
                      labelColor: Colors.white,
                      unselectedLabelColor: AppColors.textSecondary,
                      dividerColor: AppColors.border,
                      tabs: [
                        Tab(text: context.tr('videos')),
                        Tab(text: context.tr('shorts')),
                        Tab(text: context.tr('playlists')),
                        Tab(text: context.tr('about')),
                      ],
                    ),
                  ),
                ),
              ],
              body: TabBarView(
                controller: _tabs,
                children: [
                  _videos(details),
                  _shortsTab(),
                  _playlistsTab(),
                  _about(details),
                ],
              ),
            ),
    );
  }

  Widget _identity(ChannelDetails details) {
    final channel = details.channel;
    final title = channel.title.isEmpty ? widget.title : channel.title;
    final handle = channel.handle;
    final subs = channel.subscriberCount;
    final initial = title.trim().isEmpty
        ? '?'
        : title.trim().substring(0, 1).toUpperCase();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 36,
                backgroundColor: AppColors.surface,
                backgroundImage: channel.avatarUrl.isEmpty
                    ? null
                    : NetworkImage(channel.avatarUrl),
                child: channel.avatarUrl.isEmpty
                    ? Text(
                        initial,
                        style: const TextStyle(
                          color: AppColors.cyan,
                          fontWeight: FontWeight.w700,
                          fontSize: 22,
                        ),
                      )
                    : null,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleLarge),
                    if (handle.isNotEmpty)
                      Text(
                        handle,
                        style: const TextStyle(color: AppColors.textSecondary),
                      ),
                    Text(
                      subs == null
                          ? context.tr('channel')
                          : context.tr('subscribers', {
                              'count': AppFormat.compactCount(subs),
                            }),
                      style: const TextStyle(color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          FilledButton(
            onPressed: _subscribeBusy ? null : _toggleSubscribe,
            style: FilledButton.styleFrom(
              backgroundColor: _subscribed
                  ? AppColors.surface
                  : AppColors.crimson,
              foregroundColor: Colors.white,
              disabledBackgroundColor: AppColors.surface,
            ),
            child: Text(
              _subscribed ? context.tr('subscribed') : context.tr('subscribe'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _videos(ChannelDetails details) {
    final videos = _popularMode
        ? (_popular ?? const <VideoModel>[])
        : details.uploads;
    return ListView(
      padding: const EdgeInsets.only(top: 8, bottom: 28),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Row(
            children: [
              _sortChip(context.tr('latest'), !_popularMode, () {
                setState(() => _popularMode = false);
              }),
              const SizedBox(width: 8),
              _sortChip(context.tr('popular'), _popularMode, _loadPopular),
            ],
          ),
        ),
        if (_popularMode && _loadingPopular)
          const Padding(
            padding: EdgeInsets.all(28),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else if (videos.isEmpty)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              context.tr('noVideos'),
              style: const TextStyle(color: AppColors.textSecondary),
            ),
          )
        else
          for (final video in videos)
            VideoCard(video: video, onTap: () => openPlayback(context, video)),
      ],
    );
  }

  Widget _sortChip(String label, bool selected, VoidCallback onTap) {
    return Material(
      color: selected ? Colors.white : const Color(0xFF272727),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Colors.black : Colors.white,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }

  Widget _shortsTab() {
    if (_loadingShorts || _shorts == null) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    final shorts = _shorts!;
    if (shorts.isEmpty) {
      return _message(_shortsError ?? context.tr('noShortsTab'));
    }
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
        childAspectRatio: 9 / 16,
      ),
      itemCount: shorts.length,
      itemBuilder: (context, index) {
        final video = shorts[index];
        return GestureDetector(
          onTap: () {
            AppNav.to(
              ShortsScreen(
                items: [
                  for (final item in shorts) ShortVideoModel.fromVideo(item),
                ],
                initialIndex: index,
              ),
            );
          },
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Stack(
              fit: StackFit.expand,
              children: [
                YStreamImage(url: video.thumbnailUrl),
                Positioned(
                  left: 6,
                  right: 6,
                  bottom: 6,
                  child: Text(
                    video.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _playlistsTab() {
    if (_loadingPlaylists || _playlists == null) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    final playlists = _playlists!;
    if (playlists.isEmpty) {
      return _message(_playlistsError ?? context.tr('noPlaylists'));
    }
    return ListView.builder(
      padding: const EdgeInsets.only(top: 8, bottom: 28),
      itemCount: playlists.length,
      itemBuilder: (context, index) {
        final playlist = playlists[index];
        final count = playlist.videoCount;
        return ListTile(
          leading: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              width: 96,
              height: 54,
              child: YStreamImage(url: playlist.thumbnailUrl),
            ),
          ),
          title: Text(
            playlist.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            count == null
                ? context.tr('playlist')
                : context.tr('videosCount', {'count': '$count'}),
            style: const TextStyle(color: AppColors.textSecondary),
          ),
          onTap: () {
            AppNav.to(
              PlaylistScreen(
                playlistId: playlist.id,
                title: playlist.title,
              ),
            );
          },
        );
      },
    );
  }

  Widget _about(ChannelDetails details) {
    final channel = details.channel;
    final stats = <String>[
      if (channel.subscriberCount != null)
        context.tr('subscribers', {
          'count': AppFormat.compactCount(channel.subscriberCount),
        }),
      if (details.viewCount != null)
        context.tr('views', {
          'count': AppFormat.compactCount(details.viewCount),
        }),
      if (details.joinDate.isNotEmpty)
        context.tr('joined', {'date': details.joinDate}),
      if (details.country.isNotEmpty) details.country,
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        Text(
          context.tr('description'),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text(
          channel.description.isEmpty
              ? context.tr('noDescription')
              : channel.description,
          style: const TextStyle(color: AppColors.textSecondary, height: 1.4),
        ),
        if (stats.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text(
            context.tr('stats'),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          for (final line in stats)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                line,
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ),
        ],
        if (details.links.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text(
            context.tr('links'),
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          for (final link in details.links)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(link, style: const TextStyle(color: AppColors.cyan)),
            ),
        ],
      ],
    );
  }

  Widget _message(String text) {
    return ListView(
      children: [
        Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            text,
            style: const TextStyle(color: AppColors.textSecondary),
          ),
        ),
      ],
    );
  }
}

class _TabHeader extends SliverPersistentHeaderDelegate {
  _TabHeader(this.tabBar);

  final TabBar tabBar;

  @override
  double get minExtent => tabBar.preferredSize.height;

  @override
  double get maxExtent => tabBar.preferredSize.height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return ColoredBox(color: AppColors.background, child: tabBar);
  }

  @override
  bool shouldRebuild(_TabHeader oldDelegate) => oldDelegate.tabBar != tabBar;
}
