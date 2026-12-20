import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../controllers/network_controller.dart';
import '../../core/app_nav.dart';
import '../../core/app_scope.dart';
import '../../core/constants.dart';
import '../../core/l10n.dart';
import '../../models/short_video_model.dart';
import '../../services/media_session_controller.dart';
import '../../services/stream_extractor_service.dart';
import '../playback.dart';
import '../widgets/download_sheet.dart';
import '../widgets/app_drawer.dart';
import '../widgets/video_card.dart';
import 'channel_screen.dart';

class ShortsScreen extends StatefulWidget {
  const ShortsScreen({
    super.key,
    this.active = true,
    this.items = const [],
    this.initialIndex = 0,
  });

  final bool active;
  final List<ShortVideoModel> items;
  final int initialIndex;

  @override
  State<ShortsScreen> createState() => _ShortsScreenState();
}

class _ShortsScreenState extends State<ShortsScreen> with RouteAware {
  final List<ShortVideoModel> _items = [];
  final Map<String, ResolvedPlayback> _cache = {};
  final Map<String, Future<ResolvedPlayback>> _pending = {};
  late final PageController _page;
  RouteObserver<ModalRoute<void>>? _observer;
  Player? _player;
  VideoController? _video;
  StreamSubscription<bool>? _playingSub;
  Future<void> _chain = Future<void>.value();
  String? _boundId;
  String? _continuation;
  String? _searchQuery;
  String? _loadError;
  String? _playError;
  var _index = 0;
  var _ticket = 0;
  var _loading = true;
  var _paging = false;
  var _seeded = false;
  var _covered = false;
  var _muted = false;
  var _playing = false;

  @override
  void initState() {
    super.initState();
    _seeded = widget.items.isNotEmpty;
    if (_seeded) {
      _items.addAll(widget.items);
      final last = _items.length - 1;
      final start = widget.initialIndex;
      _index = start < 0 ? 0 : (start > last ? last : start);
      _loading = false;
    }
    _page = PageController(initialPage: _index);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_seeded) {
        _request(_index);
      } else {
        _load();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    final observer = YStreamScope.of(context).routeObserver;
    if (route != null && !identical(observer, _observer)) {
      _observer?.unsubscribe(this);
      _observer = observer;
      observer.subscribe(this, route);
    }
  }

  @override
  void didUpdateWidget(ShortsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active != oldWidget.active) _request(_index);
  }

  @override
  void didPushNext() {
    setState(() => _covered = true);
    _request(_index);
  }

  @override
  void didPopNext() {
    setState(() => _covered = false);
    _request(_index);
  }

  @override
  void dispose() {
    _ticket++;
    _observer?.unsubscribe(this);
    _page.dispose();
    _playingSub?.cancel();
    final player = _player;
    _player = null;
    _video = null;
    _boundId = null;
    super.dispose();
    if (player != null) {
      unawaited(
        Future<void>.delayed(Duration.zero, () async {
          try {
            await player.pause();
          } catch (_) {}
          try {
            await player.dispose();
          } catch (_) {}
        }),
      );
    }
  }

  Future<void> _load() async {
    if (!await ensureOnline(context)) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = context.tr('noInternetDot');
      });
      return;
    }
    if (!mounted) return;
    try {
      final page = await YStreamScope.of(context).innertube.shortsFeed();
      if (!mounted) return;
      final shorts = page.shorts.isNotEmpty
          ? page.shorts
          : page.videos.map(ShortVideoModel.fromVideo).toList();
      setState(() {
        _items
          ..clear()
          ..addAll(shorts);
        _searchQuery = page.searchQuery;
        _continuation = shorts.isEmpty ? null : page.continuation;
        _loading = false;
        _loadError = shorts.isEmpty ? context.tr('noShorts') : null;
      });
      if (shorts.isNotEmpty) _request(0);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = AppFormat.friendlyError(error);
      });
    }
  }

  Future<void> _loadMore() async {
    final token = _continuation;
    if (_seeded || token == null || _paging || _loading) return;
    setState(() => _paging = true);
    try {
      final innertube = YStreamScope.of(context).innertube;
      final query = _searchQuery;
      final page = query == null
          ? await innertube.browse(continuation: token)
          : await innertube.shortsFeed(continuation: token);
      if (!mounted) return;
      final seen = _items.map((item) => item.id).toSet();
      final extra = <ShortVideoModel>[
        for (final item in page.shorts)
          if (seen.add(item.id)) item,
      ];
      if (extra.isEmpty) {
        for (final video in page.videos) {
          if (seen.add(video.id)) extra.add(ShortVideoModel.fromVideo(video));
        }
      }
      setState(() {
        _items.addAll(extra);
        _continuation = extra.isEmpty ? null : page.continuation;
        _paging = false;
      });
    } catch (_) {
      if (mounted) setState(() => _paging = false);
    }
  }

  void _request(int index) {
    final ticket = ++_ticket;
    _chain = _chain.then((_) async {
      if (!mounted || ticket != _ticket) return;
      try {
        await _playIndex(index, ticket);
      } catch (error) {
        if (!mounted || ticket != _ticket) return;
        setState(() => _playError = AppFormat.friendlyError(error));
      }
    });
  }

  Future<void> _playIndex(int index, int ticket) async {
    final visible = widget.active && !_covered && _items.isNotEmpty;
    await _dropPlayer();
    if (!mounted || ticket != _ticket || !visible) return;
    if (index < 0 || index >= _items.length) return;
    final services = YStreamScope.of(context);
    await services.media.pause();
    if (!mounted || ticket != _ticket) return;
    final item = _items[index];
    ResolvedPlayback playback;
    try {
      playback = await _resolve(services.streams, item.id);
    } catch (error) {
      if (!mounted || ticket != _ticket) return;
      setState(() => _playError = AppFormat.friendlyError(error));
      return;
    }
    if (!mounted || ticket != _ticket || !widget.active || _covered) return;
    final player = Player();
    final video = VideoController(
      player,
      configuration: const VideoControllerConfiguration(
        enableHardwareAcceleration: false,
      ),
    );
    _player = player;
    _video = video;
    _boundId = item.id;
    _playError = null;
    _playing = false;
    _playingSub = player.stream.playing.listen((playing) {
      if (!mounted || _playing == playing) return;
      setState(() => _playing = playing);
    });
    setState(() {});
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || ticket != _ticket || !identical(_player, player)) return;
    await player.open(
      Media(
        playback.playbackUrl.toString(),
        httpHeaders: AppConstants.streamHeaders,
      ),
    );
    if (!mounted || ticket != _ticket || !identical(_player, player)) return;
    if (!playback.playbackIncludesAudio) {
      await attachSeparateAudio(player, playback.audioUrl);
    }
    if (!mounted || ticket != _ticket || !identical(_player, player)) return;
    await player.setVolume(_muted ? 0 : 100);
    if (!mounted || ticket != _ticket || !identical(_player, player)) return;
    setState(() => _playing = player.state.playing);
    unawaited(_prefetch(services.streams, index + 1));
  }

  Future<void> _dropPlayer() async {
    final player = _player;
    if (player == null) return;
    _player = null;
    _video = null;
    _boundId = null;
    _playing = false;
    await _playingSub?.cancel();
    _playingSub = null;
    if (mounted) setState(() {});
    try {
      await player.pause();
    } catch (_) {}
    await WidgetsBinding.instance.endOfFrame;
    try {
      await player.dispose();
    } catch (_) {}
  }

  Future<ResolvedPlayback> _resolve(StreamExtractorService streams, String id) {
    final cached = _cache[id];
    if (cached != null) return Future<ResolvedPlayback>.value(cached);
    final pending = _pending[id];
    if (pending != null) return pending;
    final future = streams.resolveShort(id).then((playback) {
      _cache[id] = playback;
      _pending.remove(id);
      _trimCache(id);
      return playback;
    });
    _pending[id] = future;
    return future;
  }

  void _trimCache(String keep) {
    if (_cache.length <= 6) return;
    final next = _index + 1 < _items.length ? _items[_index + 1].id : null;
    final drop = [
      for (final id in _cache.keys)
        if (id != keep && id != next) id,
    ];
    for (final id in drop) {
      if (_cache.length <= 6) return;
      _cache.remove(id);
    }
  }

  Future<void> _prefetch(StreamExtractorService streams, int index) async {
    if (index < 0 || index >= _items.length) return;
    try {
      await _resolve(streams, _items[index].id);
    } catch (_) {}
  }

  Future<void> _toggle() async {
    final player = _player;
    if (player == null) return;
    await player.playOrPause();
  }

  Future<void> _mute() async {
    setState(() => _muted = !_muted);
    await _player?.setVolume(_muted ? 0 : 100);
  }

  Future<void> _download(ShortVideoModel item) async {
    final services = YStreamScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final playback = await _resolve(services.streams, item.id);
      if (!mounted) return;
      final started = await showVideoDownloadSheet(context, playback);
      if (!started || !mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(context.tr('downloadStarted'))),
      );
    } catch (error) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text(AppFormat.friendlyError(error))),
      );
    }
  }

  Future<void> _openFull(ShortVideoModel item) async {
    await _dropPlayer();
    if (!mounted) return;
    await openPlayback(context, item.toVideo());
  }

  void _openChannel(ShortVideoModel item) {
    if (item.channelId.isEmpty) return;
    AppNav.to(ChannelScreen(channelId: item.channelId, title: item.author));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: [
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else if (_items.isEmpty)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  _loadError ?? context.tr('noShorts'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
              ),
            )
          else
            PageView.builder(
              scrollDirection: Axis.vertical,
              controller: _page,
              itemCount: _items.length,
              onPageChanged: (index) {
                unawaited(HapticFeedback.selectionClick());
                setState(() => _index = index);
                _request(index);
                if (index >= _items.length - 3) _loadMore();
              },
              itemBuilder: (context, index) => _pageAt(index),
            ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: YStreamHeader(title: Text(context.tr('shorts'))),
          ),
        ],
      ),
    );
  }

  Widget _pageAt(int index) {
    final item = _items[index];
    final current = index == _index;
    final showVideo =
        current &&
        widget.active &&
        !_covered &&
        _video != null &&
        _boundId == item.id;
    final bottom = MediaQuery.paddingOf(context).bottom + 28;
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(
          color: AppColors.background,
          child: YStreamImage(url: item.thumbnailUrl),
        ),
        if (showVideo)
          Video(
            controller: _video!,
            controls: NoVideoControls,
            fit: BoxFit.cover,
            pauseUponEnteringBackgroundMode: !YStreamScope.of(context)
                .settings
                .backgroundAudio,
            resumeUponEnteringForegroundMode: YStreamScope.of(context)
                .settings
                .backgroundAudio,
          ),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: showVideo ? _toggle : null,
        ),
        const IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x66000000),
                  Color(0x00000000),
                  Color(0xE60F0F13),
                ],
              ),
            ),
          ),
        ),
        if (current && showVideo && !_playing)
          const IgnorePointer(
            child: Center(
              child: Icon(
                Icons.play_arrow_rounded,
                size: 84,
                color: Colors.white,
              ),
            ),
          ),
        if (current && !showVideo && _playError == null)
          const Center(child: CircularProgressIndicator(strokeWidth: 2)),
        if (current && _playError != null)
          Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Text(
                _playError!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ),
          ),
        Positioned(
          left: 16,
          right: 88,
          bottom: bottom,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (item.author.trim().isNotEmpty)
                GestureDetector(
                  onTap: () => _openChannel(item),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 16,
                        backgroundColor: const Color(0xFF272727),
                        child: Text(
                          item.author.trim().substring(0, 1).toUpperCase(),
                          style: const TextStyle(
                            color: AppColors.cyan,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          item.author,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.cyan,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 10),
              Text(
                item.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        Positioned(
          right: 8,
          bottom: bottom,
          child: Column(
            children: [
              _tool(
                icon: _muted
                    ? Icons.volume_off_rounded
                    : Icons.volume_up_rounded,
                label: _muted ? context.tr('unmute') : context.tr('mute'),
                onPressed: _mute,
              ),
              _tool(
                icon: Icons.download_rounded,
                label: context.tr('download'),
                onPressed: () => _download(item),
              ),
              _tool(
                icon: Icons.open_in_full_rounded,
                label: context.tr('fullPlayer'),
                onPressed: () => _openFull(item),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _tool({
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(20),
        child: SizedBox(
          width: 68,
          child: Column(
            children: [
              Icon(icon, color: Colors.white, size: 28),
              const SizedBox(height: 4),
              Text(
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
