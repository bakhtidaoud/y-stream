import 'package:material_ui/material_ui.dart';

import '../../core/app_scope.dart';
import '../../core/constants.dart';
import '../../models/user_library_model.dart';
import '../../models/video_model.dart';
import '../../services/auth_service.dart';
import '../playback.dart';
import '../widgets/app_drawer.dart';
import '../widgets/empty_state.dart';
import '../widgets/video_card.dart';
import 'auth_webview_screen.dart';
import 'channel_screen.dart';
import 'playlist_screen.dart';

class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key});

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  AuthService? _auth;
  UserLibrary? _library;
  var _loading = false;
  var _wasSignedIn = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = YStreamScope.of(context).auth;
    if (!identical(auth, _auth)) {
      _auth?.removeListener(_onAuth);
      _auth = auth;
      auth.addListener(_onAuth);
    }
  }

  @override
  void dispose() {
    _auth?.removeListener(_onAuth);
    super.dispose();
  }

  void _onAuth() {
    final signedIn = _auth?.isSignedIn ?? false;
    if (signedIn == _wasSignedIn && _library != null) return;
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final services = YStreamScope.of(context);
    final signedIn = services.auth.isSignedIn;
    _wasSignedIn = signedIn;
    if (!signedIn) {
      setState(() {
        _library = null;
        _loading = false;
        _error = null;
      });
      return;
    }
    final cached = await services.cache.readLibrary();
    if (!mounted) return;
    if (cached != null) {
      setState(() {
        _library = cached;
        _loading = false;
      });
    } else {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      await services.auth.refreshProfile();
      if (!mounted) return;
      final library = await services.innertube.fetchUserLibrary();
      if (!mounted) return;
      setState(() {
        _library = library;
        _loading = false;
      });
      await services.cache.writeLibrary(library);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_library == null) _error = AppFormat.friendlyError(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = YStreamScope.of(context).auth;
    return Column(
      children: [
        const YStreamHeader(
          title: Text('Account', style: TextStyle(fontWeight: FontWeight.w600)),
        ),
        Expanded(
          child: ListenableBuilder(
            listenable: auth,
            builder: (context, _) {
              final profile = auth.profile;
              final library = _library;
              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                children: [
                  _profileCard(context, profile.signedIn),
                  if (!profile.signedIn)
                    YStreamEmpty(
                      icon: Icons.person_outline_rounded,
                      title: 'You\'re browsing as a guest',
                      message: 'Sign in to sync subscriptions, history, and playlists. The session stays encrypted on this device.',
                      actionLabel: 'Sign in',
                      onAction: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const AuthWebViewScreen(),
                          ),
                        );
                      },
                    )
                  else ...[
                    const SizedBox(height: 22),
                    const Text(
                      'Subscriptions',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 10),
                    _subscriptions(library),
                    const SizedBox(height: 18),
                    _quickCard(
                      icon: Icons.history_rounded,
                      title: 'History',
                      subtitle: library == null
                          ? 'Loading'
                          : '${library.history.length} videos',
                      onTap: () => _openHistory(library),
                    ),
                    _quickCard(
                      icon: Icons.watch_later_outlined,
                      title: 'Watch Later',
                      subtitle: library?.watchLater?.title ?? 'Playlist',
                      onTap: () => _openPlaylist(
                        library?.watchLater?.id ?? 'WL',
                        library?.watchLater?.title ?? 'Watch Later',
                      ),
                    ),
                    _quickCard(
                      icon: Icons.thumb_up_outlined,
                      title: 'Liked Videos',
                      subtitle: library?.likedVideos?.title ?? 'Playlist',
                      onTap: () => _openPlaylist(
                        library?.likedVideos?.id ?? 'LL',
                        library?.likedVideos?.title ?? 'Liked videos',
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'Playlists',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.all(20),
                        child: Center(
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    else if (_error != null)
                      Text(
                        _error!,
                        style: const TextStyle(color: AppColors.textSecondary),
                      )
                    else if (library == null || library.playlists.isEmpty)
                      const Text(
                        'No playlists yet.',
                        style: TextStyle(color: AppColors.textSecondary),
                      )
                    else
                      for (final playlist in library.playlists)
                        _quickCard(
                          icon: Icons.playlist_play_rounded,
                          title: playlist.title,
                          subtitle: playlist.videoCount == null
                              ? playlist.author
                              : '${playlist.videoCount} videos',
                          onTap: () =>
                              _openPlaylist(playlist.id, playlist.title),
                        ),
                  ],
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _profileCard(BuildContext context, bool signedIn) {
    final profile = YStreamScope.of(context).auth.profile;
    final photo = profile.avatarUrl;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 28,
            backgroundColor: AppColors.surfaceRaised,
            backgroundImage: photo == null || photo.isEmpty
                ? null
                : NetworkImage(photo),
            child: photo == null || photo.isEmpty
                ? const Icon(Icons.person_rounded, color: AppColors.cyan)
                : null,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  profile.displayName,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(
                  signedIn ? profile.subtitle : 'Not signed in',
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _subscriptions(UserLibrary? library) {
    final channels = library?.subscriptions ?? const [];
    if (_loading && channels.isEmpty) {
      return const SizedBox(
        height: 88,
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    if (channels.isEmpty) {
      return const Text(
        'No subscriptions yet.',
        style: TextStyle(color: AppColors.textSecondary),
      );
    }
    return SizedBox(
      height: 104,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: channels.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final channel = channels[index];
          final initial = channel.title.trim().isEmpty
              ? '?'
              : channel.title.trim().substring(0, 1).toUpperCase();
          return InkWell(
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => ChannelScreen(
                    channelId: channel.id,
                    title: channel.title,
                  ),
                ),
              );
            },
            child: SizedBox(
              width: 76,
              child: Column(
                children: [
                  CircleAvatar(
                    radius: 28,
                    backgroundColor: AppColors.surfaceRaised,
                    backgroundImage: channel.avatarUrl.isEmpty
                        ? null
                        : NetworkImage(channel.avatarUrl),
                    child: channel.avatarUrl.isEmpty
                        ? Text(
                            initial,
                            style: const TextStyle(
                              color: AppColors.cyan,
                              fontWeight: FontWeight.w700,
                            ),
                          )
                        : null,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    channel.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _quickCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: AppColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppColors.border),
        ),
        child: ListTile(
          leading: Icon(icon, color: AppColors.cyan),
          title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: AppColors.textSecondary),
          ),
          trailing: const Icon(
            Icons.chevron_right_rounded,
            color: AppColors.textMuted,
          ),
          onTap: onTap,
        ),
      ),
    );
  }

  void _openPlaylist(String id, String title) {
    if (id.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PlaylistScreen(playlistId: id, title: title),
      ),
    );
  }

  void _openHistory(UserLibrary? library) {
    final videos = library?.history ?? const <VideoModel>[];
    if (videos.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('No history yet.')));
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => _HistoryScreen(videos: videos)),
    );
  }
}

class _HistoryScreen extends StatelessWidget {
  const _HistoryScreen({required this.videos});

  final List<VideoModel> videos;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        title: const Text('History'),
      ),
      body: ListView.builder(
        padding: const EdgeInsets.only(top: 8, bottom: 24),
        itemCount: videos.length,
        itemBuilder: (context, index) {
          final video = videos[index];
          return VideoCard(
            video: video,
            onTap: () => openPlayback(context, video),
          );
        },
      ),
    );
  }
}
