// Extended integration test: Profile + Settings + Schedule walkthrough
// Run: cd ~/Projects/DigitalEgo && flutter test integration_test/extended_test.dart -d "iPhone 16 Pro"

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:digital_ego/main.dart' as app;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Extended E2E Tests', () {
    testWidgets('Profile, Settings, Schedule walkthrough', (tester) async {
      app.main();
      await tester.pumpAndSettle(const Duration(seconds: 3));

      // ── Profile screen tabs ──
      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();

      expect(find.text('My Profile'), findsOneWidget);
      expect(find.text('Files'), findsOneWidget);

      // Default tab shows empty profile state
      expect(find.textContaining('No profile data'), findsOneWidget);

      // Switch to Files tab
      await tester.tap(find.text('Files'));
      await tester.pumpAndSettle();
      expect(find.textContaining('~'), findsWidgets);

      // Switch back
      await tester.tap(find.text('My Profile'));
      await tester.pumpAndSettle();

      // ── Settings ──
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Moonshot'), findsWidgets);
      expect(find.textContaining('moonshot'), findsWidgets);

      // ── Schedule navigation ──
      await tester.tap(find.text('Schedule'));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.today), findsOneWidget);
      expect(find.byIcon(Icons.chevron_left), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);

      // Navigate to next day
      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pumpAndSettle();

      // Navigate back to today
      await tester.tap(find.byIcon(Icons.today));
      await tester.pumpAndSettle();

      // ── Chat send + cancel ──
      await tester.tap(find.text('Chat'));
      await tester.pumpAndSettle();

      final newChatBtn = find.text('New Chat');
      if (newChatBtn.evaluate().isNotEmpty) {
        await tester.tap(newChatBtn.first);
        await tester.pumpAndSettle();
      }

      final textField = find.byType(TextField);
      if (textField.evaluate().isNotEmpty) {
        await tester.enterText(textField, 'Hello test');
        await tester.pumpAndSettle();

        final sendBtn = find.byIcon(Icons.send);
        if (sendBtn.evaluate().isNotEmpty) {
          await tester.tap(sendBtn);
          await tester.pump(const Duration(seconds: 1));

          // Try cancel
          final cancelBtn = find.byIcon(Icons.cancel_outlined);
          if (cancelBtn.evaluate().isNotEmpty) {
            await tester.tap(cancelBtn);
            await tester.pumpAndSettle();
          }
        }
      }
    });
  });
}
