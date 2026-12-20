import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:y_stream/core/app_scope.dart';
import 'package:y_stream/core/theme.dart';
import 'package:y_stream/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('splash shows the Y-STREAM mark', (tester) async {
    SharedPreferences.setMockInitialValues({'app_language': 'en'});
    final services = YStreamServices();
    await tester.pumpWidget(YStreamApp(services: services));
    expect(find.byType(YStreamWordmark), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await services.dispose();
  });
}
