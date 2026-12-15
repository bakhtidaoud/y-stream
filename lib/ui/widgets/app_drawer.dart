import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants.dart';
import '../../core/theme.dart';
import '../screens/main_navigation_scaffold.dart';
import '../screens/settings_screen.dart';

class YStreamHeader extends StatelessWidget {
  const YStreamHeader({
    super.key,
    required this.title,
    this.actions = const [],
  });

  final Widget title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: SizedBox(
        height: 56,
        child: Row(
          children: [
            Builder(
              builder: (context) {
                final scaffold = Scaffold.maybeOf(context);
                final canDrawer = scaffold?.hasDrawer ?? false;
                return IconButton(
                  tooltip: canDrawer ? 'Menu' : 'Back',
                  onPressed: () {
                    if (canDrawer) {
                      scaffold!.openDrawer();
                    } else {
                      Navigator.of(context).maybePop();
                    }
                  },
                  icon: Icon(
                    canDrawer ? Icons.menu_rounded : Icons.arrow_back_rounded,
                  ),
                );
              },
            ),
            Expanded(child: title),
            ...actions,
          ],
        ),
      ),
    );
  }
}

class AppDrawer extends StatelessWidget {
  const AppDrawer({super.key});

  @override
  Widget build(BuildContext context) {
    return Drawer(
      backgroundColor: AppColors.background,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 28, 24, 8),
              child: YStreamWordmark(size: 24),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 0, 24, 4),
              child: Text(
                'OLED luxury playback',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 0, 24, 20),
              child: Text(
                'Build ${AppConstants.versionLabel}',
                style: TextStyle(
                  color: AppColors.cyan,
                  fontSize: 12,
                  letterSpacing: 0.4,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const Divider(color: AppColors.border, height: 1),
            _link(
              context,
              Icons.download_rounded,
              'Downloads Manager',
              (_) => MainNavigationScaffold.select(
                context,
                MainNavigationScaffold.downloads,
              ),
              popAfter: true,
            ),
            _link(
              context,
              Icons.system_update_alt_rounded,
              'Check for Updates',
              _showUpdates,
            ),
            _link(context, Icons.tune_rounded, 'Settings', (host) {
              Navigator.of(host).push(
                MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
              );
            }),
            _link(
              context,
              Icons.chat_bubble_outline_rounded,
              'Send Feedback',
              _sendFeedback,
            ),
            const Spacer(),
            const Padding(
              padding: EdgeInsets.fromLTRB(24, 12, 24, 20),
              child: Text(
                AppConstants.appName,
                style: TextStyle(color: AppColors.textMuted, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _link(
    BuildContext context,
    IconData icon,
    String label,
    void Function(BuildContext host) onTap, {
    bool popAfter = false,
  }) {
    return ListTile(
      leading: Icon(icon, color: AppColors.cyan),
      title: Text(label),
      onTap: () {
        final host = Navigator.of(context).overlay?.context ?? context;
        if (popAfter) {
          onTap(context);
          Navigator.of(context).pop();
          return;
        }
        Navigator.of(context).pop();
        onTap(host);
      },
    );
  }
}

void _showUpdates(BuildContext host) {
  showDialog<void>(
    context: host,
    builder: (context) {
      return AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Check for Updates'),
        content: const Text(
          'Y-STREAM ${AppConstants.versionLabel} is the build installed on this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      );
    },
  );
}

Future<void> _sendFeedback(BuildContext host) async {
  final note = TextEditingController();
  final sent = await showDialog<bool>(
    context: host,
    builder: (context) {
      return AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Send Feedback'),
        content: TextField(
          controller: note,
          minLines: 3,
          maxLines: 5,
          decoration: const InputDecoration(hintText: 'What should change?'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Copy'),
          ),
        ],
      );
    },
  );
  final message = note.text.trim();
  note.dispose();
  if (sent != true || message.isEmpty) return;
  await Clipboard.setData(
    ClipboardData(text: 'Y-STREAM ${AppConstants.versionLabel}\n\n$message'),
  );
  if (!host.mounted) return;
  ScaffoldMessenger.of(host).showSnackBar(
    const SnackBar(content: Text('Feedback copied to the clipboard.')),
  );
}
