import 'package:material_ui/material_ui.dart';

import 'getx.dart';

/// GetX navigation for Y-STREAM screens.
abstract final class AppNav {
  static Future<T?>? to<T>(
    Widget page, {
    Transition transition = Transition.cupertino,
    Duration duration = const Duration(milliseconds: 280),
  }) {
    return Get.to<T>(
      () => page,
      transition: transition,
      duration: duration,
      preventDuplicates: false,
    );
  }

  static Future<T?>? off<T>(
    Widget page, {
    Transition transition = Transition.fadeIn,
    Duration duration = const Duration(milliseconds: 400),
  }) {
    return Get.off<T>(
      () => page,
      transition: transition,
      duration: duration,
      preventDuplicates: false,
    );
  }

  static Future<T?>? playback<T>(Widget page) {
    return to<T>(
      page,
      transition: Transition.downToUp,
      duration: const Duration(milliseconds: 280),
    );
  }

  static Future<T?>? replacePlayback<T>(Widget page) {
    return off<T>(
      page,
      transition: Transition.downToUp,
      duration: const Duration(milliseconds: 280),
    );
  }

  static void back<T>([T? result]) {
    Get.back<T>(result: result);
  }
}
