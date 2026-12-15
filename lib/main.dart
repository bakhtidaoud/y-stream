import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'core/app_scope.dart';
import 'core/constants.dart';
import 'core/theme.dart';
import 'ui/screens/splash_screen.dart';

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
      child: MaterialApp(
        title: AppConstants.appName,
        debugShowCheckedModeBanner: false,
        theme: YStreamTheme.oled(),
        navigatorObservers: [services.routeObserver],
        home: const SplashScreen(),
      ),
    );
  }
}
