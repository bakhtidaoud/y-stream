import 'dart:async';

import 'package:lottie/lottie.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_scope.dart';
import '../../core/constants.dart';
import '../../core/theme.dart';
import 'main_navigation_scaffold.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _lottie;
  final Completer<void> _played = Completer<void>();
  var _started = false;

  @override
  void initState() {
    super.initState();
    _lottie = AnimationController(vsync: this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _boot();
  }

  Future<void> _boot() async {
    final services = YStreamScope.of(context);
    try {
      await Future.wait([
        services.settings.load(),
        services.auth.restore(),
        services.downloads.restoreLocal(),
        _played.future,
      ]);
    } on TickerCanceled {
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 700),
        reverseTransitionDuration: const Duration(milliseconds: 400),
        pageBuilder: (context, animation, secondaryAnimation) {
          return FadeTransition(
            opacity: CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
            ),
            child: const MainNavigationScaffold(),
          );
        },
      ),
    );
  }

  void _finishPlayback() {
    if (!_played.isCompleted) _played.complete();
  }

  @override
  void dispose() {
    _lottie.dispose();
    if (!_played.isCompleted) _played.complete();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: AppColors.background),
          const Positioned(
            top: -90,
            left: -70,
            child: _AmbientGlow(color: AppColors.crimson, diameter: 320),
          ),
          const Positioned(
            right: -80,
            bottom: 40,
            child: _AmbientGlow(color: AppColors.cyan, diameter: 280),
          ),
          Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox(
                  width: 240,
                  height: 240,
                  child: Lottie.asset(
                    AppConstants.splashAsset,
                    controller: _lottie,
                    onLoaded: (composition) {
                      _lottie
                        ..duration = composition.duration
                        ..forward().whenComplete(_finishPlayback);
                    },
                    errorBuilder: (context, error, stackTrace) {
                      WidgetsBinding.instance.addPostFrameCallback(
                        (_) => _finishPlayback(),
                      );
                      return const Icon(
                        Icons.play_arrow_rounded,
                        color: AppColors.cyan,
                        size: 72,
                      );
                    },
                  ),
                ),
                const YStreamWordmark(size: 28),
                const SizedBox(height: 10),
                const Text(
                  'OLED  ·  ON DEVICE',
                  style: TextStyle(
                    color: AppColors.textMuted,
                    letterSpacing: 2.4,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AmbientGlow extends StatelessWidget {
  const _AmbientGlow({required this.color, required this.diameter});

  final Color color;
  final double diameter;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: diameter,
        height: diameter,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [color.withValues(alpha: 0.22), color.withValues(alpha: 0)],
          ),
        ),
      ),
    );
  }
}
