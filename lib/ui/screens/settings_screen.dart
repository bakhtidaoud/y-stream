import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/app_scope.dart';
import '../../core/constants.dart';
import '../../services/settings_service.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = YStreamScope.of(context).settings;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: settings,
        builder: (context, _) {
          return ListView(
            children: [
              ListTile(
                title: const Text('Default playback'),
                subtitle: Text(_playbackLabel(settings.playbackPreference)),
                trailing: DropdownButton<PlaybackPreference>(
                  value: settings.playbackPreference,
                  dropdownColor: AppColors.surface,
                  items: const [
                    DropdownMenuItem(
                      value: PlaybackPreference.auto,
                      child: Text('Auto'),
                    ),
                    DropdownMenuItem(
                      value: PlaybackPreference.p1080,
                      child: Text('1080p'),
                    ),
                    DropdownMenuItem(
                      value: PlaybackPreference.p720,
                      child: Text('720p'),
                    ),
                    DropdownMenuItem(
                      value: PlaybackPreference.audioOnly,
                      child: Text('Audio only'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) settings.setPlaybackPreference(value);
                  },
                ),
              ),
              ListTile(
                title: const Text('Default download'),
                subtitle: Text(_downloadLabel(settings.downloadPreference)),
                trailing: DropdownButton<DownloadPreference>(
                  value: settings.downloadPreference,
                  dropdownColor: AppColors.surface,
                  items: const [
                    DropdownMenuItem(
                      value: DownloadPreference.bestMp4,
                      child: Text('Best MP4'),
                    ),
                    DropdownMenuItem(
                      value: DownloadPreference.audioOnly,
                      child: Text('Audio only'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) settings.setDownloadPreference(value);
                  },
                ),
              ),
              SwitchListTile(
                title: const Text('Skip intro and sponsor prompts'),
                subtitle: const Text(
                  'Offer a skip button when a chapter marks an intro or sponsor',
                ),
                value: settings.skipSegmentPrompts,
                activeThumbColor: AppColors.cyan,
                onChanged: settings.setSkipSegmentPrompts,
              ),
              ListTile(
                title: const Text('Captions'),
                subtitle: Text(settings.captionLanguage),
                trailing: DropdownButton<String>(
                  value: _captionValue(settings.captionLanguage),
                  dropdownColor: AppColors.surface,
                  items: const [
                    DropdownMenuItem(value: 'en', child: Text('English')),
                    DropdownMenuItem(value: 'ar', child: Text('Arabic')),
                    DropdownMenuItem(value: 'fr', child: Text('French')),
                    DropdownMenuItem(value: 'es', child: Text('Spanish')),
                  ],
                  onChanged: (value) {
                    if (value != null) settings.setCaptionLanguage(value);
                  },
                ),
              ),
              SwitchListTile(
                title: const Text('Background audio'),
                subtitle: const Text(
                  'Keep playing when the app leaves the foreground',
                ),
                value: settings.backgroundAudio,
                activeThumbColor: AppColors.cyan,
                onChanged: settings.setBackgroundAudio,
              ),
              ListTile(
                title: const Text('Download folder'),
                subtitle: Text(
                  settings.downloadDirectory ?? 'App documents / Y-STREAM',
                ),
                trailing: const Icon(
                  Icons.folder_open_rounded,
                  color: AppColors.cyan,
                ),
                onTap: () => _pickFolder(context),
              ),
              ListTile(
                title: const Text('App permissions'),
                subtitle: const Text('Notifications, audio, and video access'),
                onTap: openAppSettings,
              ),
              ListTile(
                title: const Text('Log out'),
                subtitle: const Text(
                  'Remove the YouTube session stored on this device',
                ),
                trailing: const Icon(
                  Icons.logout_rounded,
                  color: AppColors.crimson,
                ),
                onTap: () => _logout(context),
              ),
            ],
          );
        },
      ),
    );
  }

  String _playbackLabel(PlaybackPreference value) {
    return switch (value) {
      PlaybackPreference.auto => 'Auto',
      PlaybackPreference.p1080 => '1080p',
      PlaybackPreference.p720 => '720p',
      PlaybackPreference.audioOnly => 'Audio only',
    };
  }

  String _downloadLabel(DownloadPreference value) {
    return switch (value) {
      DownloadPreference.bestMp4 => 'Best video + audio MP4',
      DownloadPreference.audioOnly => 'Audio only',
    };
  }

  String _captionValue(String value) {
    const known = {'en', 'ar', 'fr', 'es'};
    return known.contains(value) ? value : 'en';
  }

  Future<void> _pickFolder(BuildContext context) async {
    final settings = YStreamScope.of(context).settings;
    final selected = await FilePickerPlatform.instance.getDirectoryPath(
      dialogTitle: 'Download folder',
    );
    if (selected == null) return;
    await settings.setDownloadDirectory(selected);
  }

  Future<void> _logout(BuildContext context) async {
    final auth = YStreamScope.of(context).auth;
    if (!auth.isSignedIn) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('You are not signed in.')));
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Log out'),
        content: const Text(
          'This wipes the saved YouTube cookies and session from this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await auth.signOut();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Signed out')));
  }
}
