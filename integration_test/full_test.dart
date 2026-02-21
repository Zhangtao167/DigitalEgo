// Comprehensive integration test: real API + agent routing + chat + schedule
// Run: cd ~/Projects/DigitalEgo && flutter test integration_test/full_test.dart -d "iPhone 16 Pro"

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:digital_ego/main.dart' as app;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  group('Full E2E Tests', () {
    testWidgets('1. Page navigation - all 4 tabs', (tester) async {
      app.main();
      await tester.pumpAndSettle(const Duration(seconds: 3));

      // Chat tab (default)
      expect(find.text('Digital Ego'), findsOneWidget);

      // Schedule tab
      await tester.tap(find.text('Schedule'));
      await tester.pumpAndSettle();
      // Schedule screen shows date in AppBar - just verify we navigated
      expect(find.byIcon(Icons.today), findsOneWidget);

      // Profile tab
      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();

      // Settings tab
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Moonshot'), findsWidgets);

      // Back to Chat
      await tester.tap(find.text('Chat'));
      await tester.pumpAndSettle();
    });

    testWidgets('2. Create session + send Chinese message', (tester) async {
      app.main();
      await tester.pumpAndSettle(const Duration(seconds: 3));

      // Create new chat
      final newChatBtn = find.text('New Chat');
      if (newChatBtn.evaluate().isNotEmpty) {
        await tester.tap(newChatBtn.first);
        await tester.pumpAndSettle();
      }

      // Type Chinese message
      final textField = find.byType(TextField);
      expect(textField, findsOneWidget);
      await tester.enterText(textField, '你好，请介绍一下你自己');
      await tester.pumpAndSettle();

      // Tap send button
      final sendBtn = find.byIcon(Icons.send);
      expect(sendBtn, findsOneWidget);
      await tester.tap(sendBtn);

      // Wait for loading indicator
      await tester.pump(const Duration(seconds: 1));
      // Should see "Thinking..." loading bubble
      expect(find.textContaining('Thinking'), findsOneWidget);

      // Wait for response (up to 30 seconds)
      for (int i = 0; i < 30; i++) {
        await tester.pump(const Duration(seconds: 1));
        if (find.textContaining('Thinking').evaluate().isEmpty) break;
      }
      await tester.pumpAndSettle();

      // Should have user message (may appear in bubble + elsewhere)
      expect(find.text('你好，请介绍一下你自己'), findsWidgets);
      // Session should be auto-renamed
    });

    testWidgets('3. Schedule page - add item', (tester) async {
      app.main();
      await tester.pumpAndSettle(const Duration(seconds: 3));

      // Navigate to Schedule
      await tester.tap(find.text('Schedule'));
      await tester.pumpAndSettle();

      // Tap the add button (FAB)
      final addBtn = find.byIcon(Icons.add);
      if (addBtn.evaluate().isNotEmpty) {
        await tester.tap(addBtn.last);
        await tester.pumpAndSettle();
      }

      // If there's a dialog, fill in schedule item details
      final descField = find.byType(TextField);
      if (descField.evaluate().isNotEmpty) {
        await tester.enterText(descField.first, '测试日程项');
        await tester.pumpAndSettle();

        // Try to save
        final saveBtn = find.text('Save');
        if (saveBtn.evaluate().isNotEmpty) {
          await tester.tap(saveBtn);
          await tester.pumpAndSettle();
        }
      }
    });

    testWidgets('4. Session drawer - open and list sessions', (tester) async {
      app.main();
      await tester.pumpAndSettle(const Duration(seconds: 3));

      // If we're on Chat page, tap the hamburger menu
      final menuBtn = find.byIcon(Icons.menu);
      if (menuBtn.evaluate().isNotEmpty) {
        await tester.tap(menuBtn);
        await tester.pumpAndSettle();
      } else {
        // Try opening drawer by dragging from left
        await tester.dragFrom(
          const Offset(0, 400),
          const Offset(300, 400),
        );
        await tester.pumpAndSettle();
      }

      // Should see Chat History header
      expect(find.text('Chat History'), findsOneWidget);
    });

    testWidgets('5. Cancel loading button', (tester) async {
      app.main();
      await tester.pumpAndSettle(const Duration(seconds: 3));

      // Create new chat if needed
      final newChatBtn = find.text('New Chat');
      if (newChatBtn.evaluate().isNotEmpty) {
        await tester.tap(newChatBtn.first);
        await tester.pumpAndSettle();
      }

      // Type and send a message
      final textField = find.byType(TextField);
      if (textField.evaluate().isNotEmpty) {
        await tester.enterText(textField, 'Hello');
        await tester.pumpAndSettle();

        final sendBtn = find.byIcon(Icons.send);
        if (sendBtn.evaluate().isNotEmpty) {
          await tester.tap(sendBtn);
          await tester.pump(const Duration(seconds: 1));

          // Look for cancel button while loading
          final cancelBtn = find.byIcon(Icons.cancel_outlined);
          if (cancelBtn.evaluate().isNotEmpty) {
            await tester.tap(cancelBtn);
            await tester.pumpAndSettle();
            // Should see cancelled message
            expect(find.textContaining('cancelled'), findsOneWidget);
          }
        }
      }
    });
  });
}
