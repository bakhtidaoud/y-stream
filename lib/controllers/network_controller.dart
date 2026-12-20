import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/constants.dart';
import '../core/getx.dart';
import '../core/l10n.dart';

/// Watches the device connection and reports whether the internet is reachable.
class NetworkController extends GetxController {
  final online = true.obs;
  StreamSubscription<List<ConnectivityResult>>? _subscription;

  @override
  void onInit() {
    super.onInit();
    unawaited(checkConnection());
    try {
      _subscription = Connectivity().onConnectivityChanged.listen(
        (results) {
          online.value = _connected(results);
        },
        onError: (Object error) {
          debugPrint('Connectivity watch skipped: $error');
        },
      );
    } catch (error) {
      debugPrint('Connectivity watch skipped: $error');
    }
  }

  Future<bool> checkConnection() async {
    try {
      final results = await Connectivity().checkConnectivity();
      online.value = _connected(results);
    } catch (error) {
      debugPrint('Connectivity check skipped: $error');
    }
    return online.value;
  }

  Future<void> openInternetSettings() async {
    try {
      await const MethodChannel(
        AppConstants.sessionChannel,
      ).invokeMethod<void>('openInternetSettings');
    } catch (error) {
      debugPrint('Internet settings skipped: $error');
    }
  }

  bool _connected(List<ConnectivityResult> results) {
    if (results.isEmpty) return false;
    return results.any((result) => result != ConnectivityResult.none);
  }

  @override
  void onClose() {
    unawaited(_subscription?.cancel());
    _subscription = null;
    super.onClose();
  }
}

/// Returns false and shows a message when the device is offline.
Future<bool> ensureOnline(BuildContext context) async {
  final network = Get.find<NetworkController>();
  final connected = await network.checkConnection();
  if (connected) return true;
  if (!context.mounted) return false;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(context.tr('noInternetDot'))),
  );
  return false;
}

class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final online = Get.find<NetworkController>().online.value;
      if (online) return const SizedBox.shrink();
      return Material(
        color: AppBanner.offline,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                const Icon(Icons.wifi_off_rounded, color: Colors.white, size: 18),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    context.tr('noInternet'),
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    });
  }
}

abstract final class AppBanner {
  static const offline = Color(0xFF8E1B24);
}
