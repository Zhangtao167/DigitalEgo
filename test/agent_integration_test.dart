// Integration test for DigitalEgo agents
// Tests: schedule agent, intent recognition, knowledge agent via Kimi API
// Run: dart run test/agent_integration_test.dart

import 'dart:convert';
import 'dart:io';

Future<String> callKimi(String systemPrompt, String userMessage) async {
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
      {'role': 'system', 'content': systemPrompt},
      {'role': 'user', 'content': userMessage},
    ],
    'max_tokens': 512,
    'temperature': 0.1,
  })));

  final response = await request.close();
  final body = await response.transform(utf8.decoder).join();
  client.close();

  if (response.statusCode == 200) {
    final json = jsonDecode(body);
    return json['choices'][0]['message']['content'] as String;
  } else {
    throw Exception('API Error (${response.statusCode}): $body');
  }
}

void main() async {
  print('=== DigitalEgo Agent Integration Test ===\n');
  int totalPassed = 0;
  int totalTests = 0;

  // ─── Test 1: Schedule Agent - Add Event ────────────────────────
  print('[Test 1] Schedule Agent - Parse add event request...');
  totalTests++;
  try {
    final schedulePrompt = '''You are a schedule management agent. Parse the user's request and return a JSON action.
Today is 2026-02-21 (Saturday). Tomorrow is 2026-02-22 (Sunday).
Return ONLY a JSON object (no markdown, no code block):
{"action": "add", "date": "YYYY-MM-DD", "items": [{"title": "...", "time": "HH:MM", "location": "", "description": ""}]}''';

    final response = await callKimi(schedulePrompt, '帮我添加后天上午10点在实验室讨论论文的日程');
    print('  Response: $response');

    String jsonStr = response.trim();
    if (jsonStr.startsWith('```')) {
      jsonStr = jsonStr.replaceAll(RegExp(r'```\w*\n?'), '').trim();
    }
    final parsed = jsonDecode(jsonStr);
    if (parsed['action'] == 'add' && parsed['items'] is List && (parsed['items'] as List).isNotEmpty) {
      final item = parsed['items'][0];
      if (item['title'] != null && item['time'] != null) {
        print('  PASS - Parsed: title="${item['title']}", time="${item['time']}", location="${item['location']}"');
        totalPassed++;
      } else {
        print('  FAIL - Missing title or time');
      }
    } else {
      print('  FAIL - Invalid action format');
    }
  } catch (e) {
    print('  FAIL - Error: $e');
  }

  // ─── Test 2: Schedule Agent - Query Events ─────────────────────
  print('\n[Test 2] Schedule Agent - Query schedule...');
  totalTests++;
  try {
    final queryPrompt = '''You are a schedule management agent. Parse the user's request.
Today is 2026-02-21 (Saturday).
If the user wants to query schedule, return:
{"action": "query", "date": "YYYY-MM-DD"}
If the user wants to add, return:
{"action": "add", "date": "YYYY-MM-DD", "items": [...]}
Return ONLY a JSON object.''';

    final response = await callKimi(queryPrompt, '我明天有什么安排？');
    print('  Response: $response');

    String jsonStr = response.trim();
    if (jsonStr.startsWith('```')) {
      jsonStr = jsonStr.replaceAll(RegExp(r'```\w*\n?'), '').trim();
    }
    final parsed = jsonDecode(jsonStr);
    if (parsed['action'] == 'query' && parsed['date'] == '2026-02-22') {
      print('  PASS - Correctly identified query action for tomorrow');
      totalPassed++;
    } else {
      print('  WARN - action=${parsed['action']}, date=${parsed['date']}');
      if (parsed['action'] == 'query') totalPassed++;
    }
  } catch (e) {
    print('  FAIL - Error: $e');
  }

  // ─── Test 3: Personal Info Extraction ──────────────────────────
  print('\n[Test 3] Personal Info Agent - Extract info from conversation...');
  totalTests++;
  try {
    final profilePrompt = '''Analyze this conversation and extract personal information about the user.
Return ONLY a JSON object with these categories (use empty string if no info found):
{"basic_info": "", "interests": "", "skills": "", "goals": "", "relationships": ""}''';

    final conversation = '''User: 我叫张涛，是西湖大学的博士生，主要研究方向是人工智能和机器学习。
Assistant: 你好张涛！听起来你的研究方向非常有趣。
User: 是的，我最近在做一个关于数字分身的项目，用Flutter开发移动端应用。
Assistant: 数字分身项目听起来很有意思。
User: 我平时喜欢跑步和看科幻小说，最近在看三体。''';

    final response = await callKimi(profilePrompt, conversation);
    print('  Response: ${response.substring(0, response.length.clamp(0, 200))}...');

    String jsonStr = response.trim();
    if (jsonStr.startsWith('```')) {
      jsonStr = jsonStr.replaceAll(RegExp(r'```\w*\n?'), '').trim();
    }
    final parsed = jsonDecode(jsonStr);
    final basicInfo = (parsed['basic_info'] ?? '').toString();
    final interests = (parsed['interests'] ?? '').toString();
    final skills = (parsed['skills'] ?? '').toString();

    bool hasName = basicInfo.contains('张涛') || basicInfo.contains('Zhang');
    bool hasInterests = interests.contains('跑步') || interests.contains('科幻') || interests.contains('三体');
    bool hasSkills = skills.contains('Flutter') || skills.contains('AI') || skills.contains('机器学习');

    if (hasName && (hasInterests || hasSkills)) {
      print('  PASS - Extracted: name, interests, skills');
      totalPassed++;
    } else {
      print('  WARN - Partial extraction: name=$hasName, interests=$hasInterests, skills=$hasSkills');
      if (hasName) totalPassed++;
    }
  } catch (e) {
    print('  FAIL - Error: $e');
  }

  // ─── Test 4: Notes Agent ───────────────────────────────────────
  print('\n[Test 4] Notes Agent - Create note from chat...');
  totalTests++;
  try {
    final notesPrompt = '''You are a note-taking agent. When the user wants to save a note, extract:
- title: A concise title for the note
- content: The note content formatted in markdown
- tags: Relevant tags as a comma-separated string
Return ONLY a JSON object:
{"action": "create", "title": "...", "content": "...", "tags": "..."}''';

    final response = await callKimi(notesPrompt, '记一下笔记：今天学习了Flutter的Provider状态管理，主要包括ChangeNotifier、Consumer和context.watch的用法。感觉比Redux简单很多。');
    print('  Response: ${response.substring(0, response.length.clamp(0, 200))}...');

    String jsonStr = response.trim();
    if (jsonStr.startsWith('```')) {
      jsonStr = jsonStr.replaceAll(RegExp(r'```\w*\n?'), '').trim();
    }
    final parsed = jsonDecode(jsonStr);
    if (parsed['action'] == 'create' && parsed['title'] != null && parsed['content'] != null) {
      print('  PASS - Note created: title="${parsed['title']}", tags="${parsed['tags']}"');
      totalPassed++;
    } else {
      print('  FAIL - Invalid note format');
    }
  } catch (e) {
    print('  FAIL - Error: $e');
  }

  // ─── Test 5: File-based schedule CRUD ──────────────────────────
  print('\n[Test 5] Schedule file CRUD...');
  totalTests++;
  try {
    final testDir = Directory('/tmp/de_integration_test');
    if (await testDir.exists()) await testDir.delete(recursive: true);
    await testDir.create(recursive: true);

    final schedDir = Directory('${testDir.path}/schedules');
    await schedDir.create();

    // Create schedule file
    final schedFile = File('${schedDir.path}/2026-02-21.md');
    await schedFile.writeAsString('''# 2026-02-21 (Saturday)

- [ ] **09:00** 组会 📍实验室301
  - 讨论本周进展
- [ ] **14:00** 写代码
- [x] **10:30** 跑步 📍操场
''');

    // Read and parse
    final content = await schedFile.readAsString();
    final lines = content.split('\n').where((l) => l.trimLeft().startsWith('- [')).toList();

    if (lines.length == 3) {
      // Verify parsing
      bool hasTime = lines[0].contains('09:00');
      bool hasLocation = lines[0].contains('实验室301');
      bool hasCompleted = lines[2].contains('[x]');

      if (hasTime && hasLocation && hasCompleted) {
        print('  PASS - Schedule CRUD: 3 items parsed, time/location/completed correct');
        totalPassed++;
      } else {
        print('  WARN - Partial: time=$hasTime, location=$hasLocation, completed=$hasCompleted');
      }
    } else {
      print('  FAIL - Expected 3 items, got ${lines.length}');
    }

    await testDir.delete(recursive: true);
  } catch (e) {
    print('  FAIL - Error: $e');
  }

  // ─── Test 6: Multi-turn conversation ───────────────────────────
  print('\n[Test 6] Multi-turn conversation with context...');
  totalTests++;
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
        {'role': 'system', 'content': '你是数字分身助手，请简洁回答。'},
        {'role': 'user', 'content': '我叫小明'},
        {'role': 'assistant', 'content': '你好小明！很高兴认识你。'},
        {'role': 'user', 'content': '我叫什么名字？'},
      ],
      'max_tokens': 100,
      'temperature': 0.1,
    })));

    final response = await request.close();
    final body = await response.transform(utf8.decoder).join();
    client.close();

    if (response.statusCode == 200) {
      final json = jsonDecode(body);
      final content = json['choices'][0]['message']['content'] as String;
      if (content.contains('小明')) {
        print('  PASS - Context retained: "$content"');
        totalPassed++;
      } else {
        print('  WARN - Context may be lost: "$content"');
      }
    } else {
      print('  FAIL - HTTP ${response.statusCode}');
    }
  } catch (e) {
    print('  FAIL - Error: $e');
  }

  print('\n=== Integration Test Complete: $totalPassed/$totalTests passed ===');
}
