import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../core/app_nav.dart';
import '../../core/app_scope.dart';
import '../../core/constants.dart';
import '../../core/l10n.dart';
import '../../core/crypto_utils.dart';
import '../../services/auth_service.dart';

class AuthWebViewScreen extends StatefulWidget {
  const AuthWebViewScreen({super.key});

  @override
  State<AuthWebViewScreen> createState() => _AuthWebViewScreenState();
}

class _AuthWebViewScreenState extends State<AuthWebViewScreen> {
  WebViewController? _controller;
  final _progress = ValueNotifier<int>(0);
  final _busy = ValueNotifier<bool>(false);
  bool _capturing = false;

  @override
  void initState() {
    super.initState();
    unawaited(_ime(pan: false));
    unawaited(_open());
  }

  @override
  void dispose() {
    _progress.dispose();
    _busy.dispose();
    unawaited(_ime(pan: false));
    super.dispose();
  }

  Future<void> _ime({required bool pan}) async {
    try {
      await const MethodChannel(AppConstants.sessionChannel)
          .invokeMethod<void>('setImeMode', {'pan': pan});
    } catch (error) {
      debugPrint('Keyboard mode skipped: $error');
    }
  }

  Future<void> _open() async {
    final controller = WebViewController();
    await controller.setJavaScriptMode(JavaScriptMode.unrestricted);
    await controller.setBackgroundColor(AppColors.background);
    await controller.setUserAgent(AppConstants.mobileWebUserAgent);
    await controller.setNavigationDelegate(
      NavigationDelegate(
        onProgress: (value) {
          if (_progress.value != value) _progress.value = value;
        },
        onNavigationRequest: (request) => NavigationDecision.navigate,
        onPageFinished: (url) {
          if (_finishedSignIn(url)) unawaited(_capture(automatic: true));
        },
      ),
    );
    final platform = controller.platform;
    if (platform is AndroidWebViewController) {
      await platform.setUseWideViewPort(true);
      await AndroidWebViewCookieManager(
        const PlatformWebViewCookieManagerCreationParams(),
      ).setAcceptThirdPartyCookies(platform, true);
    }
    if (!mounted) return;
    setState(() => _controller = controller);
    await controller.loadRequest(Uri.parse(AppConstants.signInUrl));
  }

  bool _finishedSignIn(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    final host = uri.host;
    if (host.contains('accounts.google.com')) return false;
    return host == 'youtube.com' || host.endsWith('.youtube.com');
  }

  Future<void> _capture({required bool automatic}) async {
    if (_capturing) return;
    _capturing = true;
    if (!automatic) _busy.value = true;
    try {
      final auth = YStreamScope.of(context).auth;
      final cookies = await auth.readWebViewCookies();
      if (!mounted) return;
      if (cookies == null || !sessionLooksSignedIn(cookies)) {
        if (!automatic) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(context.tr('finishSignIn'))),
          );
        }
        return;
      }
      final sapisid = CryptoUtils.cookieValue(cookies, 'SAPISID');
      final loginInfo = CryptoUtils.cookieValue(cookies, 'LOGIN_INFO');
      final sid = CryptoUtils.cookieValue(cookies, 'SID');
      final hsid = CryptoUtils.cookieValue(cookies, 'HSID');
      await auth.saveSession(
        cookies,
        sapisid: sapisid,
        loginInfo: loginInfo,
        sid: sid,
        hsid: hsid,
      );
      if (!mounted) return;
      AppNav.back(true);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(AppFormat.friendlyError(error))));
    } finally {
      _capturing = false;
      if (!automatic) _busy.value = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(context.tr('signIn')),
        actions: [
          ValueListenableBuilder<bool>(
            valueListenable: _busy,
            builder: (context, busy, _) {
              return TextButton(
                onPressed: busy ? null : () => _capture(automatic: false),
                child: Text(context.tr('done')),
              );
            },
          ),
        ],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 3,
            child: ValueListenableBuilder<int>(
              valueListenable: _progress,
              builder: (context, value, _) {
                if (value <= 0 || value >= 100) return const SizedBox.shrink();
                return LinearProgressIndicator(
                  value: value / 100,
                  color: AppColors.crimson,
                );
              },
            ),
          ),
          Expanded(
            child: controller == null
                ? const Center(child: CircularProgressIndicator())
                : WebViewWidget.fromPlatformCreationParams(
                    params: AndroidWebViewWidgetCreationParams(
                      controller: controller.platform,
                      displayWithHybridComposition: true,
                      gestureRecognizers: {
                        Factory<OneSequenceGestureRecognizer>(
                          () => EagerGestureRecognizer(),
                        ),
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
