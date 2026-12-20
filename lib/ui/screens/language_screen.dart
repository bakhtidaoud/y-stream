import 'package:material_ui/material_ui.dart';

import '../../core/app_nav.dart';
import '../../core/app_scope.dart';
import '../../core/constants.dart';
import '../../core/l10n.dart';
import '../../core/theme.dart';
import 'main_navigation_scaffold.dart';

class LanguageScreen extends StatefulWidget {
  const LanguageScreen({super.key, this.fromSettings = false});

  final bool fromSettings;

  @override
  State<LanguageScreen> createState() => _LanguageScreenState();
}

class _LanguageScreenState extends State<LanguageScreen> {
  late String _selected;
  var _seeded = false;

  @override
  void initState() {
    super.initState();
    _selected = L10n.deviceCode();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_seeded) return;
    _seeded = true;
    final stored = YStreamScope.of(context).settings.appLanguage;
    if (stored.isNotEmpty) _selected = stored;
  }

  Future<void> _continue() async {
    await YStreamScope.of(context).settings.setAppLanguage(_selected);
    if (!mounted) return;
    if (widget.fromSettings) {
      AppNav.back();
      return;
    }
    AppNav.off(const MainNavigationScaffold());
  }

  @override
  Widget build(BuildContext context) {
    final preview = L10n(_selected);
    return Directionality(
      textDirection: preview.rtl ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: widget.fromSettings
            ? AppBar(title: Text(preview('language')))
            : null,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const YStreamWordmark(size: 26),
                const SizedBox(height: 28),
                Text(
                  preview('chooseLanguage'),
                  style: const TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  preview('chooseLanguageHint'),
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 24),
                _choice('en', preview('english')),
                const SizedBox(height: 10),
                _choice('fr', preview('french')),
                const SizedBox(height: 10),
                _choice('ar', preview('arabic')),
                const Spacer(),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.crimson,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(48),
                  ),
                  onPressed: _continue,
                  child: Text(preview('continueLabel')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _choice(String code, String label) {
    final selected = _selected == code;
    return Material(
      color: selected ? AppColors.surfaceRaised : AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: selected ? AppColors.cyan : AppColors.border,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => setState(() => _selected = code),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (selected)
                const Icon(Icons.check_circle_rounded, color: AppColors.cyan),
            ],
          ),
        ),
      ),
    );
  }
}
