import 'package:material_ui/material_ui.dart';

import '../../controllers/network_controller.dart';
import '../../core/app_scope.dart';
import '../../core/constants.dart';
import '../../core/l10n.dart';
import '../widgets/app_drawer.dart';
import '../widgets/mini_player_bar.dart';
import '../widgets/shared_link_sheet.dart';
import 'account_screen.dart';
import 'downloads_screen.dart';
import 'home_screen.dart';
import 'shorts_screen.dart';

class MainNavigationScaffold extends StatefulWidget {
  const MainNavigationScaffold({super.key});

  static const home = 0;
  static const shorts = 1;
  static const downloads = 2;
  static const account = 3;

  static void select(BuildContext context, int index) {
    context.findAncestorStateOfType<_MainNavigationScaffoldState>()?.select(
      index,
    );
  }

  @override
  State<MainNavigationScaffold> createState() => _MainNavigationScaffoldState();
}

class _MainNavigationScaffoldState extends State<MainNavigationScaffold> {
  int _index = MainNavigationScaffold.home;
  final Set<int> _built = {MainNavigationScaffold.home};

  @override
  void initState() {
    super.initState();
    listenForSharedYoutubeLinks(
      _openSharedLink,
      onPlaybackAction: _onPlaybackAction,
      onPictureInPicture: _onPictureInPicture,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _takeSharedLink();
    });
  }

  Future<void> _takeSharedLink() async {
    try {
      final link = await takeSharedYoutubeLink();
      if (!mounted || link == null || link.isEmpty) return;
      await handleSharedYoutubeLink(context, link);
    } catch (error) {
      debugPrint('Shared link skipped: $error');
    }
  }

  void _openSharedLink(String link) {
    if (!mounted) return;
    handleSharedYoutubeLink(context, link);
  }

  void _onPlaybackAction(String action) {
    if (!mounted) return;
    YStreamScope.of(context).media.handleNotificationAction(action);
  }

  void _onPictureInPicture(bool active) {
    if (!mounted) return;
    YStreamScope.of(context).media.setPictureInPicture(active);
  }

  void select(int index) {
    if (index == _index ||
        index < MainNavigationScaffold.home ||
        index > MainNavigationScaffold.account) {
      return;
    }
    setState(() {
      _index = index;
      _built.add(index);
    });
  }

  @override
  Widget build(BuildContext context) {
    final pages = <int, Widget>{
      MainNavigationScaffold.home: const HomeScreen(),
      MainNavigationScaffold.shorts: ShortsScreen(active: _index == MainNavigationScaffold.shorts),
      MainNavigationScaffold.downloads: const DownloadsScreen(),
      MainNavigationScaffold.account: const AccountScreen(),
    };

    return Scaffold(
      backgroundColor: AppColors.background,
      drawer: const AppDrawer(),
      body: Column(
        children: [
          const OfflineBanner(),
          Expanded(
            child: Stack(
              children: [
                for (final entry in pages.entries)
                  if (_built.contains(entry.key))
                    Offstage(
                      offstage: _index != entry.key,
                      child: TickerMode(
                        enabled: _index == entry.key,
                        child: entry.value,
                      ),
                    ),
              ],
            ),
          ),
          const MiniPlayerBar(reserveWhenCovered: true),
          NavigationBar(
            selectedIndex: _index,
            backgroundColor: AppColors.surface,
            indicatorColor: AppColors.crimson.withValues(alpha: 0.16),
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            onDestinationSelected: select,
            destinations: [
              NavigationDestination(
                icon: const Icon(Icons.home_rounded),
                selectedIcon: const Icon(Icons.home_rounded),
                label: context.tr('home'),
              ),
              NavigationDestination(
                icon: const Icon(Icons.play_circle_outline_rounded),
                selectedIcon: const Icon(Icons.play_circle_rounded),
                label: context.tr('shorts'),
              ),
              NavigationDestination(
                icon: const Icon(Icons.download_rounded),
                selectedIcon: const Icon(Icons.download_rounded),
                label: context.tr('downloads'),
              ),
              NavigationDestination(
                icon: const Icon(Icons.person_rounded),
                selectedIcon: const Icon(Icons.person_rounded),
                label: context.tr('account'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
