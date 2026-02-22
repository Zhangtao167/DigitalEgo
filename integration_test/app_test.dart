// End-to-end integration test for DigitalEgo
// Run: cd ~/Projects/DigitalEgo && flutter test integration_test/app_test.dart -d "iPhone 16 Pro"

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:digital_ego/main.dart' as app;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('DigitalEgo E2E Tests', () {
    testWidgets('Full app walkthrough', (tester) async {
      app.main();
      await tester.pumpAndSettle(const Duration(seconds: 3));

      // 1. Verify all 4 tabs visible
      expect(find.text('Chat'), findsOneWidget);
      expect(find.text('Schedule'), findsOneWidget);
      expect(find.text('Profile'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);

      // 2. Navigate to Schedule
      await tester.tap(find.text('Schedule'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.today), findsOneWidget);

      // 3. Navigate to Profile - check tabs
      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();
      expect(find.text('My Profile'), findsOneWidget);
      expect(find.text('Files'), findsOneWidget);

      // 4. Navigate to Settings - check API config
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Moonshot'), findsWidgets);
      // Check test button exists
      expect(find.byIcon(Icons.wifi_tethering), findsWidgets);

      // 5. Back to Chat
      await tester.tap(find.text('Chat'));
      await tester.pumpAndSettle();

      // 6. Create new chat and type message
      final newChatBtn = find.text('New Chat');
      if (newChatBtn.evaluate().isNotEmpty) {
        await tester.tap(newChatBtn.first);
        await tester.pumpAndSettle();
      }

      // Should see text input
      final textField = find.byType(TextField);
      expect(textField, findsOneWidget);

      // Type a Chinese message
      await tester.enterText(textField, '你好');
      await tester.pumpAndSettle();
      expect(find.text('你好'), findsOneWidget);

      // 7. Schedule date navigation
      await tester.tap(find.text('Schedule'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.today));
      await tester.pumpAndSettle();
    });
  });
}
