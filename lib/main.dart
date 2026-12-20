import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'core/app_scope.dart';
import 'core/constants.dart';
import 'core/getx.dart';
import 'core/theme.dart';
import 'services/settings_service.dart';
import 'ui/screens/splash_screen.dart';
import 'ui/widgets/mini_player_bar.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MediaKit.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: AppColors.background,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  runApp(YStreamApp(services: YStreamServices()));
}

class YStreamApp extends StatelessWidget {
  const YStreamApp({super.key, required this.services});

  final YStreamServices services;

  @override
  Widget build(BuildContext context) {
    return YStreamScope(
      services: services,
      child: GetBuilder<SettingsService>(
        builder: (settings) {
          final code = settings.languageCode;
          return MaterialApp(
            title: AppConstants.appName,
            debugShowCheckedModeBanner: false,
            theme: YStreamTheme.oled(),
            locale: Locale(code),
            supportedLocales: const [
              Locale('en'),
              Locale('fr'),
              Locale('ar'),
            ],
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
            ],
            navigatorKey: Get.key,
            navigatorObservers: [
              services.routeObserver,
              services.miniPlayerRoute,
              GetObserver(),
            ],
            builder: (context, child) {
              return MiniPlayerOverlay(child: child ?? const SizedBox.shrink());
            },
            home: const SplashScreen(),
          );
        },
      ),
    );
  }
}
