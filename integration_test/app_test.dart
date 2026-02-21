// End-to-end integration test for DigitalEgo
// Run: cd ~/Projects/DigitalEgo && flutter test integration_test/app_test.dart

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:digital_ego/main.dart' as app;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('DigitalEgo E2E Tests', () {
    testWidgets('Page navigation works', (tester) async {
      app.main();
      await tester.pumpAndSettle(const Duration(seconds: 3));

      // Verify Chat tab is visible and selected
      expect(find.text('Chat'), findsOneWidget);
      expect(find.text('Schedule'), findsOneWidget);
      expect(find.text('Profile'), findsOneWidget);
      expect(find.text('Settings'), findsOneWidget);

      // Navigate to Schedule
      await tester.tap(find.text('Schedule'));
      await tester.pumpAndSettle();

      // Navigate to Profile
      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();

      // Navigate to Settings
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();

      // Navigate back to Chat
      await tester.tap(find.text('Chat'));
      await tester.pumpAndSettle();
    });

    testWidgets('Create new chat session', (tester) async {
      app.main();
      await tester.pumpAndSettle(const Duration(seconds: 3));

      // Tap "New Chat" button (on empty state)
      final newChatButton = find.text('New Chat');
      if (newChatButton.evaluate().isNotEmpty) {
        await tester.tap(newChatButton.first);
        await tester.pumpAndSettle();
      }

      // Should see text input
      expect(find.byType(TextField), findsOneWidget);

      // Type a message
      await tester.enterText(find.byType(TextField), '你好');
      await tester.pumpAndSettle();

      // Verify text was entered
      expect(find.text('你好'), findsOneWidget);
    });

    testWidgets('Settings page shows API config', (tester) async {
      app.main();
      await tester.pumpAndSettle(const Duration(seconds: 3));

      // Navigate to Settings
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();

      // Should see default Moonshot config
      expect(find.textContaining('Moonshot'), findsWidgets);
    });
  });
}
