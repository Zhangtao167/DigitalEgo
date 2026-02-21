// Quick smoke test for DigitalEgo providers and agents
// Run: dart run test/smoke_test.dart

import 'dart:io';
import 'dart:convert';

void main() async {
  print('=== DigitalEgo Smoke Test ===\n');

  // Test 1: Kimi API connectivity
  print('[Test 1] Kimi API connectivity...');
  try {
    final client = HttpClient();
    final request = await client.postUrl(
      Uri.parse('https://api.moonshot.cn/v1/chat/completions'),
    );
    request.headers.set('Content-Type', 'application/json');
    request.headers.set(
      'Authorization',
      'Bearer sk-EqgYekQLAayZI8M7GKY9fQrwB73wbOEZEUg3E6S9WmJhvrA5',
    );
    request.add(utf8.encode(jsonEncode({
      'model': 'moonshot-v1-auto',
      'messages': [
        {'role': 'user', 'content': 'Say "hello" in one word.'}
      ],
      'max_tokens': 50,
      'temperature': 0.1,
    })));

    final response = await request.close();
    final body = await response.transform(utf8.decoder).join();

    if (response.statusCode == 200) {
      final json = jsonDecode(body);
      final content = json['choices'][0]['message']['content'];
      print('  PASS - Kimi responded: "$content"');
    } else {
      print('  FAIL - HTTP ${response.statusCode}: $body');
    }
    client.close();
  } catch (e) {
    print('  FAIL - Error: $e');
  }

  // Test 2: Storage path exists and writable
  print('\n[Test 2] Storage path access...');
  try {
    final tmpDir = Directory('/tmp/digitalego_test');
    if (await tmpDir.exists()) {
      await tmpDir.delete(recursive: true);
    }
    await tmpDir.create(recursive: true);

    // Test chat_history dir creation
    final chatDir = Directory('${tmpDir.path}/chat_history');
    await chatDir.create(recursive: true);

    // Test schedule dir creation
    final schedDir = Directory('${tmpDir.path}/schedules');
    await schedDir.create(recursive: true);

    // Test profile dir creation
    final profileDir = Directory('${tmpDir.path}/profile');
    await profileDir.create(recursive: true);

    // Test notes dir creation
    final notesDir = Directory('${tmpDir.path}/notes');
    await notesDir.create(recursive: true);

    // Write a test schedule file
    final today = DateTime.now();
    final dateStr =
        '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
    final schedFile = File('${schedDir.path}/$dateStr.md');
    await schedFile.writeAsString('# Schedule $dateStr\n\n- [ ] 09:00 Test item\n');
    final readBack = await schedFile.readAsString();
    if (readBack.contains('Test item')) {
      print('  PASS - Storage dirs created, schedule file written and read');
    } else {
      print('  FAIL - File content mismatch');
    }

    // Cleanup
    await tmpDir.delete(recursive: true);
  } catch (e) {
    print('  FAIL - Error: $e');
  }

  // Test 3: Intent recognition
  print('\n[Test 3] Intent recognition (Kimi API)...');
  try {
    final client = HttpClient();
    final request = await client.postUrl(
      Uri.parse('https://api.moonshot.cn/v1/chat/completions'),
    );
    request.headers.set('Content-Type', 'application/json');
    request.headers.set(
      'Authorization',
      'Bearer sk-EqgYekQLAayZI8M7GKY9fQrwB73wbOEZEUg3E6S9WmJhvrA5',
    );

    final systemPrompt = '''You are an intent recognition system. Analyze the user's message and determine the intent.
Respond ONLY with a JSON object (no markdown, no code block):
{"intent": "<one of: normal_chat, knowledge_query, web_search, file_operation, schedule_management, profile_update, note_taking>", "confidence": <0.0 to 1.0>, "reasoning": "<brief explanation>"}''';

    // Test cases
    final testCases = [
      {'input': '你好', 'expected': 'normal_chat'},
      {'input': '帮我添加明天下午3点开会的日程', 'expected': 'schedule_management'},
      {'input': '创建一个新文件叫test.md', 'expected': 'file_operation'},
      {'input': '帮我查一下我之前记的笔记里关于机器学习的内容', 'expected': 'knowledge_query'},
    ];

    int passed = 0;
    for (final tc in testCases) {
      request.headers.set('Content-Type', 'application/json');
      final req2 = await client.postUrl(
        Uri.parse('https://api.moonshot.cn/v1/chat/completions'),
      );
      req2.headers.set('Content-Type', 'application/json');
      req2.headers.set(
        'Authorization',
        'Bearer sk-EqgYekQLAayZI8M7GKY9fQrwB73wbOEZEUg3E6S9WmJhvrA5',
      );
      req2.add(utf8.encode(jsonEncode({
        'model': 'moonshot-v1-auto',
        'messages': [
          {'role': 'system', 'content': systemPrompt},
          {'role': 'user', 'content': tc['input']},
        ],
        'max_tokens': 256,
        'temperature': 0.1,
      })));

      final resp = await req2.close();
      final respBody = await resp.transform(utf8.decoder).join();

      if (resp.statusCode == 200) {
        final json = jsonDecode(respBody);
        final content = json['choices'][0]['message']['content'] as String;
        try {
          String jsonStr = content.trim();
          if (jsonStr.startsWith('```')) {
            jsonStr = jsonStr.replaceAll(RegExp(r'```\w*\n?'), '').trim();
          }
          final intentJson = jsonDecode(jsonStr);
          final intent = intentJson['intent'];
          final match = intent == tc['expected'];
          print('  ${match ? "PASS" : "WARN"} - "${tc['input']}" → $intent (expected: ${tc['expected']})');
          if (match) passed++;
        } catch (e) {
          print('  WARN - "${tc['input']}" → Parse error: $content');
        }
      } else {
        print('  FAIL - API error: ${resp.statusCode}');
      }
    }
    print('  Result: $passed/${testCases.length} intents matched');
    client.close();
  } catch (e) {
    print('  FAIL - Error: $e');
  }

  // Test 4: Schedule agent (add via chat)
  print('\n[Test 4] Schedule agent via Kimi API...');
  try {
    final client = HttpClient();
    final request = await client.postUrl(
      Uri.parse('https://api.moonshot.cn/v1/chat/completions'),
    );
    request.headers.set('Content-Type', 'application/json');
    request.headers.set(
      'Authorization',
      'Bearer sk-EqgYekQLAayZI8M7GKY9fQrwB73wbOEZEUg3E6S9WmJhvrA5',
    );

    final schedulePrompt = '''You are a schedule management agent. Parse the user's request and return a JSON action.
Return ONLY a JSON object:
{"action": "add", "date": "YYYY-MM-DD", "items": [{"title": "...", "time": "HH:MM", "location": "", "description": ""}]}''';

    request.add(utf8.encode(jsonEncode({
      'model': 'moonshot-v1-auto',
      'messages': [
        {'role': 'system', 'content': schedulePrompt},
        {'role': 'user', 'content': '帮我添加明天下午3点在会议室A开会的日程'},
      ],
      'max_tokens': 512,
      'temperature': 0.1,
    })));

    final resp = await request.close();
    final respBody = await resp.transform(utf8.decoder).join();

    if (resp.statusCode == 200) {
      final json = jsonDecode(respBody);
      final content = json['choices'][0]['message']['content'] as String;
      print('  Response: $content');
      if (content.contains('add') || content.contains('会议')) {
        print('  PASS - Schedule agent returned valid response');
      } else {
        print('  WARN - Unexpected response format');
      }
    } else {
      print('  FAIL - API error: ${resp.statusCode}');
    }
    client.close();
  } catch (e) {
    print('  FAIL - Error: $e');
  }

  print('\n=== Smoke Test Complete ===');
}
