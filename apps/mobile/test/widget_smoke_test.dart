import 'package:tinnistar/app/tinnistar_app.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('login screen renders', (tester) async {
    SharedPreferences.setMockInitialValues(const <String, Object>{});
    _mockSecureStorage();
    await tester.pumpWidget(const TinniStarApp());
    await tester.pumpAndSettle();

    expect(find.text('Tinni Star'), findsOneWidget);
    expect(find.text('Continue with Google'), findsOneWidget);
    expect(find.text('Continue as guest'), findsNothing);
  });
}

/// flutter_secure_storage has no plugin in widget tests, so its channel
/// call never completes and startup (which reads the saved session token
/// from secure storage) hangs on the loading spinner forever. Answer the
/// channel with no saved token instead — same pattern as _mockPackageInfo
/// in feedback_crash_report_test.dart.
void _mockSecureStorage() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
    const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
    (call) async {
      if (call.method == 'read' || call.method == 'readAll') {
        return null;
      }
      return null;
    },
  );
}
