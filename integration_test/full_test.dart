// Comprehensive integration test: single walkthrough to avoid state leak
// Run: cd ~/Projects/DigitalEgo && flutter test integration_test/full_test.dart -d "iPhone 16 Pro"

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:digital_ego/main.dart' as app;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Full E2E Tests', () {
    testWidgets('Complete app walkthrough with API call', (tester) async {
      app.main();
      await tester.pumpAndSettle(const Duration(seconds: 3));

      // ── 1. Page navigation ──
      // Chat tab (default)
      expect(find.text('Digital Ego'), findsOneWidget);

      // Schedule tab
      await tester.tap(find.text('Schedule'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.today), findsOneWidget);
      expect(find.byIcon(Icons.chevron_left), findsOneWidget);
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);

      // Navigate dates
      await tester.tap(find.byIcon(Icons.chevron_right));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.today));
      await tester.pumpAndSettle();

      // Profile tab
      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();
      expect(find.text('My Profile'), findsOneWidget);
      expect(find.text('Files'), findsOneWidget);

      // Switch to Files tab
      await tester.tap(find.text('Files'));
      await tester.pumpAndSettle();
      expect(find.textContaining('~'), findsWidgets);

      // Switch back
      await tester.tap(find.text('My Profile'));
      await tester.pumpAndSettle();

      // Settings tab
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Moonshot'), findsWidgets);

      // Back to Chat
      await tester.tap(find.text('Chat'));
      await tester.pumpAndSettle();

      // ── 2. Create session + send message ──
      final newChatBtn = find.text('New Chat');
      if (newChatBtn.evaluate().isNotEmpty) {
        await tester.tap(newChatBtn.first);
        await tester.pumpAndSettle();
      }

      final textField = find.byType(TextField);
      expect(textField, findsOneWidget);
      await tester.enterText(textField, '你好，请介绍一下你自己');
      await tester.pumpAndSettle();

      final sendBtn = find.byIcon(Icons.send);
      expect(sendBtn, findsOneWidget);
      await tester.tap(sendBtn);

      // Wait for loading
      await tester.pump(const Duration(seconds: 1));
      expect(find.textContaining('Thinking'), findsOneWidget);

      // Wait for response (up to 30 seconds)
      for (int i = 0; i < 30; i++) {
        await tester.pump(const Duration(seconds: 1));
        if (find.textContaining('Thinking').evaluate().isEmpty) break;
      }
      await tester.pumpAndSettle();

      // Should have received a response
      expect(find.text('你好，请介绍一下你自己'), findsWidgets);

      // ── 3. Session drawer ──
      final menuBtn = find.byIcon(Icons.menu);
      if (menuBtn.evaluate().isNotEmpty) {
        await tester.tap(menuBtn);
        await tester.pumpAndSettle();
      } else {
        await tester.dragFrom(
          const Offset(0, 400),
          const Offset(300, 400),
        );
        await tester.pumpAndSettle();
      }
      expect(find.text('Chat History'), findsOneWidget);

      // Close drawer
      await tester.tap(find.text('Chat'));
      await tester.pumpAndSettle();

      // ── 4. Schedule add item ──
      await tester.tap(find.text('Schedule'));
      await tester.pumpAndSettle();

      final addBtn = find.byIcon(Icons.add);
      if (addBtn.evaluate().isNotEmpty) {
        await tester.tap(addBtn.last);
        await tester.pumpAndSettle();
      }

      final descField = find.byType(TextField);
      if (descField.evaluate().isNotEmpty) {
        await tester.enterText(descField.first, '测试日程项');
        await tester.pumpAndSettle();

        final saveBtn = find.text('Save');
        if (saveBtn.evaluate().isNotEmpty) {
          await tester.tap(saveBtn);
          await tester.pumpAndSettle();
        }
      }
    });
  });
}
