import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_nav.dart';
import '../../core/constants.dart';
import '../../core/l10n.dart';
import '../../core/theme.dart';
import '../screens/local_music_screen.dart';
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
                final drawer = _drawerHost(context);
                return IconButton(
                  tooltip: drawer == null
                      ? context.tr('back')
                      : context.tr('menu'),
                  onPressed: () {
                    if (drawer == null) {
                      AppNav.back();
                    } else {
                      drawer.openDrawer();
                    }
                  },
                  icon: Icon(
                    drawer == null
                        ? Icons.arrow_back_rounded
                        : Icons.menu_rounded,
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

ScaffoldState? _drawerHost(BuildContext context) {
  final nearest = Scaffold.maybeOf(context);
  if (nearest != null && nearest.hasDrawer) return nearest;
  ScaffoldState? host;
  context.visitAncestorElements((element) {
    final state = element is StatefulElement ? element.state : null;
    if (state is ScaffoldState && state.hasDrawer) {
      host = state;
      return false;
    }
    return true;
  });
  return host;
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
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 4),
              child: Text(
                context.tr('oledPlayback'),
                style: const TextStyle(color: AppColors.textSecondary),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
              child: Text(
                context.tr('buildLabel', {
                  'version': AppConstants.versionLabel,
                }),
                style: const TextStyle(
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
              Icons.library_music_rounded,
              context.tr('localMusic'),
              (host) {
                AppNav.to(const LocalMusicScreen());
              },
            ),
            _link(
              context,
              Icons.download_rounded,
              context.tr('downloadsManager'),
              (_) => MainNavigationScaffold.select(
                context,
                MainNavigationScaffold.downloads,
              ),
              popAfter: true,
            ),
            _link(
              context,
              Icons.system_update_alt_rounded,
              context.tr('checkUpdates'),
              _showUpdates,
            ),
            _link(context, Icons.tune_rounded, context.tr('settings'), (host) {
              AppNav.to(const SettingsScreen());
            }),
            _link(
              context,
              Icons.chat_bubble_outline_rounded,
              context.tr('sendFeedback'),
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
          AppNav.back();
          return;
        }
        AppNav.back();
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
        title: Text(context.tr('checkUpdates')),
        content: Text(
          context.tr('updatesBody', {'version': AppConstants.versionLabel}),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.tr('close')),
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
        title: Text(context.tr('sendFeedback')),
        content: TextField(
          controller: note,
          minLines: 3,
          maxLines: 5,
          decoration: InputDecoration(hintText: context.tr('feedbackHint')),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.tr('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.tr('copy')),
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
    SnackBar(content: Text(host.tr('feedbackCopied'))),
  );
}
