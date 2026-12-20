import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/app_nav.dart';
import '../../core/app_scope.dart';
import '../../core/constants.dart';
import '../../core/getx.dart';
import '../../core/l10n.dart';
import '../../services/settings_service.dart';
import 'language_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text(context.tr('settings'))),
      body: GetBuilder<SettingsService>(
        builder: (settings) {
          return ListView(
            children: [
              ListTile(
                title: Text(context.tr('language')),
                subtitle: Text(_languageLabel(context, settings.languageCode)),
                trailing: const Icon(
                  Icons.language_rounded,
                  color: AppColors.cyan,
                ),
                onTap: () => AppNav.to(const LanguageScreen(fromSettings: true)),
              ),
              ListTile(
                title: Text(context.tr('defaultPlayback')),
                subtitle: Text(
                  _playbackLabel(context, settings.playbackPreference),
                ),
                trailing: DropdownButton<PlaybackPreference>(
                  value: settings.playbackPreference,
                  dropdownColor: AppColors.surface,
                  items: [
                    DropdownMenuItem(
                      value: PlaybackPreference.auto,
                      child: Text(context.tr('auto')),
                    ),
                    DropdownMenuItem(
                      value: PlaybackPreference.p1080,
                      child: const Text('1080p'),
                    ),
                    DropdownMenuItem(
                      value: PlaybackPreference.p720,
                      child: const Text('720p'),
                    ),
                    DropdownMenuItem(
                      value: PlaybackPreference.audioOnly,
                      child: Text(context.tr('audioOnly')),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) settings.setPlaybackPreference(value);
                  },
                ),
              ),
              ListTile(
                title: Text(context.tr('defaultDownload')),
                subtitle: Text(
                  _downloadLabel(context, settings.downloadPreference),
                ),
                trailing: DropdownButton<DownloadPreference>(
                  value: settings.downloadPreference,
                  dropdownColor: AppColors.surface,
                  items: [
                    DropdownMenuItem(
                      value: DownloadPreference.bestMp4,
                      child: Text(context.tr('bestMp4')),
                    ),
                    DropdownMenuItem(
                      value: DownloadPreference.audioOnly,
                      child: Text(context.tr('audioOnly')),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) settings.setDownloadPreference(value);
                  },
                ),
              ),
              SwitchListTile(
                title: Text(context.tr('skipPrompts')),
                subtitle: Text(context.tr('skipPromptsHint')),
                value: settings.skipSegmentPrompts,
                activeThumbColor: AppColors.cyan,
                onChanged: settings.setSkipSegmentPrompts,
              ),
              ListTile(
                title: Text(context.tr('captions')),
                subtitle: Text(settings.captionLanguage),
                trailing: DropdownButton<String>(
                  value: _captionValue(settings.captionLanguage),
                  dropdownColor: AppColors.surface,
                  items: [
                    DropdownMenuItem(
                      value: 'en',
                      child: Text(context.tr('english')),
                    ),
                    DropdownMenuItem(
                      value: 'ar',
                      child: Text(context.tr('arabic')),
                    ),
                    DropdownMenuItem(
                      value: 'fr',
                      child: Text(context.tr('french')),
                    ),
                    DropdownMenuItem(
                      value: 'es',
                      child: Text(context.tr('spanish')),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) settings.setCaptionLanguage(value);
                  },
                ),
              ),
              SwitchListTile(
                title: Text(context.tr('backgroundAudio')),
                subtitle: Text(context.tr('backgroundAudioHint')),
                value: settings.backgroundAudio,
                activeThumbColor: AppColors.cyan,
                onChanged: settings.setBackgroundAudio,
              ),
              ListTile(
                title: Text(context.tr('downloadFolder')),
                subtitle: Text(
                  settings.downloadDirectory ?? context.tr('defaultFolder'),
                ),
                trailing: const Icon(
                  Icons.folder_open_rounded,
                  color: AppColors.cyan,
                ),
                onTap: () => _pickFolder(context),
              ),
              ListTile(
                title: Text(context.tr('appPermissions')),
                subtitle: Text(context.tr('permissionsHint')),
                onTap: openAppSettings,
              ),
              ListTile(
                title: Text(context.tr('logOut')),
                subtitle: Text(context.tr('logOutHint')),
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

  String _languageLabel(BuildContext context, String code) {
    return switch (code) {
      'fr' => context.tr('french'),
      'ar' => context.tr('arabic'),
      _ => context.tr('english'),
    };
  }

  String _playbackLabel(BuildContext context, PlaybackPreference value) {
    return switch (value) {
      PlaybackPreference.auto => context.tr('auto'),
      PlaybackPreference.p1080 => '1080p',
      PlaybackPreference.p720 => '720p',
      PlaybackPreference.audioOnly => context.tr('audioOnly'),
    };
  }

  String _downloadLabel(BuildContext context, DownloadPreference value) {
    return switch (value) {
      DownloadPreference.bestMp4 => context.tr('bestVideoMp4'),
      DownloadPreference.audioOnly => context.tr('audioOnly'),
    };
  }

  String _captionValue(String value) {
    const known = {'en', 'ar', 'fr', 'es'};
    return known.contains(value) ? value : 'en';
  }

  Future<void> _pickFolder(BuildContext context) async {
    final settings = YStreamScope.of(context).settings;
    final selected = await FilePickerPlatform.instance.getDirectoryPath(
      dialogTitle: context.tr('downloadFolder'),
    );
    if (selected == null) return;
    await settings.setDownloadDirectory(selected);
  }

  Future<void> _logout(BuildContext context) async {
    final auth = YStreamScope.of(context).auth;
    if (!auth.isSignedIn) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('notSignedInSnack'))),
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text(context.tr('logOut')),
        content: Text(context.tr('logOutBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.tr('cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.tr('logOut')),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await auth.signOut();
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(context.tr('signedOut'))));
  }
}
