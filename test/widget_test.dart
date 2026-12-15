import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:y_stream/core/app_scope.dart';
import 'package:y_stream/core/theme.dart';
import 'package:y_stream/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('splash shows the Y-STREAM mark', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final services = YStreamServices();
    await tester.pumpWidget(YStreamApp(services: services));
    expect(find.byType(YStreamWordmark), findsOneWidget);
    await services.dispose();
  });
}
