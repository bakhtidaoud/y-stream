import 'package:material_ui/material_ui.dart';

/// Tracks page routes so the mini player can follow the user off the home tabs.
class MiniPlayerRoute extends NavigatorObserver {
  final ValueNotifier<int> depth = ValueNotifier(0);

  var _pending = 0;
  var _scheduled = false;

  bool get covered => depth.value > 1;

  void _publish(int next) {
    _pending = next < 0 ? 0 : next;
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (depth.value != _pending) depth.value = _pending;
    });
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute) _publish(_pending + 1);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute) _publish(_pending - 1);
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute) _publish(_pending - 1);
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final added = newRoute is PageRoute ? 1 : 0;
    final removed = oldRoute is PageRoute ? 1 : 0;
    _publish(_pending + added - removed);
  }
}
