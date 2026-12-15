import 'package:material_ui/material_ui.dart';

import '../../core/constants.dart';
import '../widgets/app_drawer.dart';
import '../widgets/mini_player_bar.dart';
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
          const MiniPlayerBar(),
          NavigationBar(
            selectedIndex: _index,
            backgroundColor: AppColors.surface,
            indicatorColor: AppColors.crimson.withValues(alpha: 0.16),
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            onDestinationSelected: select,
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.home_rounded),
                selectedIcon: Icon(Icons.home_rounded),
                label: 'Home',
              ),
              NavigationDestination(
                icon: Icon(Icons.play_circle_outline_rounded),
                selectedIcon: Icon(Icons.play_circle_rounded),
                label: 'Shorts',
              ),
              NavigationDestination(
                icon: Icon(Icons.download_rounded),
                selectedIcon: Icon(Icons.download_rounded),
                label: 'Downloads',
              ),
              NavigationDestination(
                icon: Icon(Icons.person_rounded),
                selectedIcon: Icon(Icons.person_rounded),
                label: 'Account',
              ),
            ],
          ),
        ],
      ),
    );
  }
}
