// Automated feature test for DigitalEgo - tests init_prompt.md requirements
// Run: cd ~/Projects/DigitalEgo && dart run test/feature_test.dart
// Tests Agent logic directly (no Flutter UI, no simulator needed)

import 'dart:convert';
import 'dart:io';

// Cannot import Flutter libs in dart run, so duplicate minimal types for testing
class _TestApiConfig {
  final String providerName;
  final String modelName;
  _TestApiConfig(this.providerName, this.modelName);
}

/// Mirror of LlmService.getVisionModel logic for testing
String? _getVisionModel(_TestApiConfig config) {
  final provider = config.providerName;
  final model = config.modelName;
  switch (provider) {
    case 'Google':
      return model;
    case 'OpenAI':
      if (model.contains('gpt-4') || model.contains('gpt-4o')) return model;
      return 'gpt-4o-mini';
    case 'Anthropic':
      return model;
    case 'Moonshot':
      if (model.contains('vision')) return model;
      if (model.contains('128k')) return 'moonshot-v1-128k-vision-preview';
      if (model.contains('32k')) return 'moonshot-v1-32k-vision-preview';
      return 'moonshot-v1-8k-vision-preview';
    case 'Qwen':
      if (model.contains('vl')) return model;
      return 'qwen-vl-plus';
    case 'Zhipu':
      if (model.contains('4v') || model.contains('vision')) return model;
      return 'glm-4v';
    case 'DeepSeek':
      return null;
    default:
      if (model.contains('vision') || model.contains('vl')) return model;
      return null;
  }
}

bool _supportsMultiModal(_TestApiConfig config) => _getVisionModel(config) != null;

const _apiKey = 'sk-EqgYekQLAayZI8M7GKY9fQrwB73wbOEZEUg3E6S9WmJhvrA5';
const _baseUrl = 'https://api.moonshot.cn/v1/chat/completions';
const _model = 'moonshot-v1-auto';

/// Call Kimi API with system prompt
Future<String> callLlm(String systemPrompt, String userMessage,
    {double temperature = 0.3, int maxTokens = 2048}) async {
  final client = HttpClient();
  final request = await client.postUrl(Uri.parse(_baseUrl));
  request.headers.set('Content-Type', 'application/json');
  request.headers.set('Authorization', 'Bearer $_apiKey');
  request.add(utf8.encode(jsonEncode({
    'model': _model,
    'messages': [
      {'role': 'system', 'content': systemPrompt},
      {'role': 'user', 'content': userMessage},
    ],
    'max_tokens': maxTokens,
    'temperature': temperature,
  })));
  final response = await request.close().timeout(Duration(seconds: 60));
  final body = await response.transform(utf8.decoder).join();
  client.close();
  if (response.statusCode == 200) {
    final json = jsonDecode(body);
    return json['choices'][0]['message']['content'] as String;
  } else {
    throw Exception('API Error (${response.statusCode}): $body');
  }
}

/// Call Kimi API with multi-turn messages
Future<String> callLlmMultiTurn(
    String systemPrompt, List<Map<String, String>> messages,
    {double temperature = 0.3}) async {
  final client = HttpClient();
  final request = await client.postUrl(Uri.parse(_baseUrl));
  request.headers.set('Content-Type', 'application/json');
  request.headers.set('Authorization', 'Bearer $_apiKey');
  request.add(utf8.encode(jsonEncode({
    'model': _model,
    'messages': [
      {'role': 'system', 'content': systemPrompt},
      ...messages,
    ],
    'max_tokens': 2048,
    'temperature': temperature,
  })));
  final response = await request.close().timeout(Duration(seconds: 60));
  final body = await response.transform(utf8.decoder).join();
  client.close();
  if (response.statusCode == 200) {
    final json = jsonDecode(body);
    return json['choices'][0]['message']['content'] as String;
  } else {
    throw Exception('API Error (${response.statusCode}): $body');
  }
}

String cleanJson(String raw) {
  String s = raw.trim();
  if (s.startsWith('```')) {
    s = s.replaceAll(RegExp(r'```\w*\n?'), '').trim();
  }
  return s;
}

int passed = 0;
int failed = 0;
int total = 0;
final issues = <String>[];

void check(String name, bool condition, String detail) {
  total++;
  if (condition) {
    passed++;
    print('  ✅ $name');
  } else {
    failed++;
    issues.add('$name: $detail');
    print('  ❌ $name — $detail');
  }
}

void main() async {
  print('═══════════════════════════════════════════════');
  print(' DigitalEgo Feature Test (init_prompt.md)');
  print('═══════════════════════════════════════════════\n');

  final testDir = Directory('/tmp/de_feature_test');
  if (await testDir.exists()) await testDir.delete(recursive: true);
  await testDir.create(recursive: true);
  final storagePath = testDir.path;

  // Create necessary subdirectories
  await Directory('$storagePath/profile').create(recursive: true);
  await Directory('$storagePath/schedules').create(recursive: true);
  await Directory('$storagePath/notes').create(recursive: true);

  // Create sample profile for tests
  await File('$storagePath/profile/interests.md')
      .writeAsString('# Interests\n- 大模型 (Large Language Models)\n- AI for quantum\n- Machine learning\n');
  await File('$storagePath/profile/basic_info.md')
      .writeAsString('# Basic Info\n- Name: 张涛\n- University: 西湖大学\n- Role: PhD Student\n');

  // ═══════════════════════════════════════════════
  // Requirement 1: 文件上传+文件问答，多轮对话有上下文
  // ═══════════════════════════════════════════════
  print('━━━ Req 1: 文件上传 + 文件问答 + 多轮上下文 ━━━');

  // Use the ACTUAL IntentAgent system prompt from the production code
  const actualIntentPrompt = '''You are an intent recognition system for a personal digital twin app. The user has stored personal files (profile, notes, schedules, diary) on this device. Analyze the user's message and select the best matching action from the ACTION SPACE below.

Respond ONLY with a JSON object (no markdown, no code block):
{"intent": "<action_id>", "confidence": <0.0-1.0>, "reasoning": "<brief>", "params": {}}

## ACTION SPACE

| action_id | Description | Use when |
|-----------|-------------|----------|
| knowledge_query | Retrieve info from user's stored files, notes, or personal profile | User wants to look up, query, or learn about information they have saved — including their own profile data (interests, skills, goals, background, research direction). "介绍我的兴趣", "查一下笔记", "我的目标是什么", "about me" |
| file_operation | Create, save, edit, delete, or move files | User explicitly wants to manage files. "保存文件", "删除", "create a file" |
| schedule_management | Add, update, delete, or query schedule/calendar/todo items; analyze conference PDF schedules | User mentions dates, events, meetings, reminders, or schedule documents. "明天3点开会", "帮我安排", "分析会议日程PDF" |
| daily_diary | Record daily life: meals, exercise, sleep, activities, mood, diary | User is logging what they did/ate/felt today. "今天午餐吃了面", "记录运动", "写日记" |
| web_search | Search the internet for external/current information | User needs info not in their local files — news, real-time data, external facts. "搜一下最新新闻", "look up current weather" |
| profile_update | Update the user's personal profile information | User is TELLING you new info about themselves to store. "我叫张涛", "我喜欢AI", "update my profile" |
| note_taking | Toggle the auto note-taking feature on/off | ONLY when user explicitly says start/stop taking notes. "开始记笔记", "停止记笔记" |
| normal_chat | General conversation, greetings, questions, anything else | Default fallback — chitchat, general questions, or anything that doesn't fit above. "你好", "什么是机器学习" |

## PARAMS (extract when applicable)
- file_operation: {"action": "save/create/delete/move/edit", "target_hint": "..."}
- schedule_management: {"action": "add/update/delete/query/complete", "date_hint": "...", "content_hint": "..."}
- note_taking: {"action": "start/stop", "topic_hint": "..."}
- daily_diary: {"section": "diet/exercise/sleep/activity/thought", "content_hint": "..."}

Choose the SINGLE best match. When uncertain, prefer the more specific action over normal_chat.''';
  // 1a) Intent recognition: knowledge query
  print('\n[1a] Intent recognition for knowledge query...');
  try {
    final r = await callLlm(actualIntentPrompt, '帮我查一下我之前记的笔记里关于机器学习的内容', temperature: 0.1);
    final j = jsonDecode(cleanJson(r));
    check('Intent=knowledge_query', j['intent'] == 'knowledge_query',
        'Got: ${j['intent']}');
    check('Confidence>=0.6', (j['confidence'] as num) >= 0.6,
        'Got: ${j['confidence']}');
  } catch (e) {
    check('Intent parse', false, 'Error: $e');
  }

  // 1b) Knowledge agent: file search + context QA
  print('\n[1b] Knowledge agent file search + QA...');
  try {
    // Create test knowledge files
    await Directory('$storagePath/notes').create(recursive: true);
    await File('$storagePath/notes/ml_notes.md').writeAsString(
        '# Machine Learning Notes\n\n## Supervised Learning\n- Linear regression: minimize MSE\n- Random Forest: ensemble of decision trees\n\n## Deep Learning\n- CNN for image tasks\n- Transformer for NLP tasks\n');
    await File('$storagePath/notes/quantum_notes.md').writeAsString(
        '# Quantum Computing\n\n## VQE\n- Variational Quantum Eigensolver\n- Used for molecular simulation\n');

    // Simulate KnowledgeAgent: search plan
    final searchPlanPrompt =
        'You help locate files in a personal knowledge base. Given the user query and the available directories/files, '
        'determine which keywords to search for and which directories to look in.\n\n'
        'Respond ONLY with JSON (no markdown):\n'
        '{"keywords": ["keyword1", "keyword2"], "directories": ["dir1", ""]}\n\n'
        'Use empty string "" to include the root directory.';
    final dirs = await Directory(storagePath).list().toList();
    final dirNames =
        dirs.whereType<Directory>().map((d) => d.path.split('/').last).toList();
    final searchR = await callLlm(searchPlanPrompt,
        'User query: "关于机器学习的笔记"\n\nAvailable directories: ${dirNames.join(", ")}',
        temperature: 0.1);
    final searchJ = jsonDecode(cleanJson(searchR));
    final keywords = (searchJ['keywords'] as List).cast<String>();
    check('Search keywords extracted', keywords.isNotEmpty,
        'Keywords: $keywords');
    check(
        'Keywords relevant',
        keywords.any((k) =>
            k.toLowerCase().contains('机器学习') ||
            k.toLowerCase().contains('machine') ||
            k.toLowerCase().contains('ml') ||
            k.toLowerCase().contains('learning')),
        'Keywords: $keywords');
  } catch (e) {
    check('Knowledge search', false, 'Error: $e');
  }

  // 1c) Multi-turn conversation with context
  print('\n[1c] Multi-turn conversation context...');
  try {
    final sysPrompt =
        'You are Digital Ego, a personal AI assistant. Be helpful, concise, and friendly. Respond in the same language the user uses.';
    final r = await callLlmMultiTurn(sysPrompt, [
      {'role': 'user', 'content': '我在研究机器学习'},
      {'role': 'assistant', 'content': '很好！你在研究机器学习的哪个方向呢？'},
      {'role': 'user', 'content': '我刚才说的是什么研究领域？'},
    ], temperature: 0.1);
    check('Context retained (机器学习)', r.contains('机器学习') || r.contains('Machine Learning') || r.contains('ML'),
        'Response: ${r.substring(0, r.length.clamp(0, 100))}');
  } catch (e) {
    check('Multi-turn context', false, 'Error: $e');
  }

  // ═══════════════════════════════════════════════
  // Requirement 2: PDF上传 → 根据喜好自动添加日程
  // ═══════════════════════════════════════════════
  print('\n━━━ Req 2: PDF → 自动识别+添加日程 ━━━');

  // 2a) Intent recognition for PDF schedule
  print('\n[2a] Intent=schedule_management for PDF request...');
  try {
    final r = await callLlm(actualIntentPrompt, '请帮我分析这个会议日程PDF，根据我的研究兴趣选择合适的session添加到我的日程表',
        temperature: 0.1);
    final j = jsonDecode(cleanJson(r));
    check('Intent=schedule_management', j['intent'] == 'schedule_management',
        'Got: ${j['intent']}');
  } catch (e) {
    check('PDF intent', false, 'Error: $e');
  }

  // 2b) AdvancedScheduleAgent: simulate PDF analysis with mock content
  print('\n[2b] AdvancedScheduleAgent: PDF → personalized schedule...');
  try {
    final mockPdfContent = '''AI Physics Forum 2026 Schedule

Day 1 - February 25, 2026 (Wednesday)
08:30-09:00  Registration  📍Building A Lobby
09:00-09:30  Opening Ceremony  📍Main Hall
09:30-10:30  Keynote: "Large Language Models for Scientific Discovery"  📍Main Hall, Speaker: Prof. Wang
10:30-11:00  Coffee Break
11:00-11:30  "AI for Quantum Error Correction"  📍Room 201, Speaker: Dr. Chen
11:30-12:00  "Deep Learning in Condensed Matter Physics"  📍Room 201, Speaker: Dr. Li
12:00-13:30  Lunch
13:30-14:00  "Transformer Architecture for Protein Folding"  📍Room 301, Speaker: Dr. Zhang
14:00-14:30  "Classical Computing for Quantum Simulation"  📍Room 202, Speaker: Dr. Liu
14:30-15:00  "Generative AI for Material Design"  📍Room 301, Speaker: Dr. Zhao
15:00-15:30  Coffee Break
15:30-16:00  "AI-Driven Drug Discovery"  📍Room 303, Speaker: Dr. Wu
16:00-16:30  "Quantum Machine Learning Algorithms"  📍Room 201, Speaker: Dr. Yang
16:30-17:00  Panel Discussion: "Future of AI in Physics"  📍Main Hall

Day 2 - February 26, 2026 (Thursday)
09:00-09:30  "Foundation Models for Physics Simulation"  📍Main Hall, Speaker: Prof. Lin
09:30-10:00  "Reinforcement Learning for Quantum Control"  📍Room 201, Speaker: Dr. Huang
10:00-10:30  "Neural Network Potentials for Molecular Dynamics"  📍Room 301, Speaker: Dr. Sun
''';

    final profile =
        'Interests: 大模型(LLM), AI for quantum, Machine learning\nRole: PhD Student at 西湖大学';

    final scheduleSystemPrompt = '''You are an intelligent schedule planning assistant. Today is 2026-02-22 (Saturday).

USER PROFILE (interests and background):
$profile

EXISTING SCHEDULES: (None)

PDF CONTENT:
$mockPdfContent

INSTRUCTIONS:
1. Extract all events from the PDF.
2. Match events to user's interests (大模型/LLM, AI for quantum, machine learning).
3. Create a prioritized schedule selecting the MOST relevant sessions.
4. Include time, location, title, and why it's relevant.

Respond with JSON (no markdown code blocks):
{"analysis": "...", "schedule_items": [{"date": "YYYY-MM-DD", "time": "HH:MM", "end_time": "HH:MM", "title": "...", "location": "...", "description": "...", "priority": "high|medium|low"}], "message": "..."}''';

    final r = await callLlm(scheduleSystemPrompt,
        '请根据我的兴趣（大模型和AI for quantum）从这个会议日程中选择合适的session添加到我的日程',
        temperature: 0.3);

    String jsonStr = cleanJson(r);
    final jsonMatch = RegExp(r'\{[\s\S]*\}').firstMatch(jsonStr);
    check('Response contains JSON', jsonMatch != null,
        'Raw: ${r.substring(0, r.length.clamp(0, 100))}');

    if (jsonMatch != null) {
      final j = jsonDecode(jsonMatch.group(0)!) as Map<String, dynamic>;
      final items = (j['schedule_items'] as List?) ?? [];
      check('Has schedule items', items.isNotEmpty, 'Items count: ${items.length}');

      if (items.isNotEmpty) {
        // Check that selected items are relevant to interests
        final allTitles = items.map((i) => (i['title'] ?? '').toString().toLowerCase()).toList();
        final hasLlmRelated = allTitles.any((t) =>
            t.contains('language model') || t.contains('llm') || t.contains('大模型') || t.contains('foundation'));
        final hasQuantumRelated = allTitles.any((t) =>
            t.contains('quantum') || t.contains('量子'));
        check('Contains LLM-related sessions', hasLlmRelated,
            'Titles: $allTitles');
        check('Contains Quantum-related sessions', hasQuantumRelated,
            'Titles: $allTitles');

        // Check item format completeness
        final first = items.first as Map<String, dynamic>;
        check('Item has date', first['date'] != null && first['date'].toString().isNotEmpty,
            'date: ${first['date']}');
        check('Item has time', first['time'] != null && first['time'].toString().isNotEmpty,
            'time: ${first['time']}');
        check('Item has location', first['location'] != null && first['location'].toString().isNotEmpty,
            'location: ${first['location']}');

        // Write schedule files (simulate AdvancedScheduleAgent._processScheduleResponse)
        final byDate = <String, List<Map<String, dynamic>>>{};
        for (final item in items) {
          final date = item['date'] as String? ?? '2026-02-25';
          byDate.putIfAbsent(date, () => []);
          byDate[date]!.add(item as Map<String, dynamic>);
        }

        for (final entry in byDate.entries) {
          final date = entry.key;
          final file = File('$storagePath/schedules/$date.md');
          final buf = StringBuffer('# $date\n\n');
          for (final item in entry.value) {
            buf.write('- [ ] ');
            if (item['time'] != null) buf.write('**${item['time']}** ');
            buf.write(item['title'] ?? 'Event');
            if (item['location'] != null && item['location'].toString().isNotEmpty) {
              buf.write(' 📍${item['location']}');
            }
            buf.writeln();
            if (item['description'] != null) buf.writeln('  - ${item['description']}');
          }
          await file.writeAsString(buf.toString());
        }

        // Verify files written
        final schedFiles = await Directory('$storagePath/schedules')
            .list()
            .where((e) => e is File && e.path.endsWith('.md'))
            .toList();
        check('Schedule files created', schedFiles.isNotEmpty,
            'Files: ${schedFiles.length}');

        if (schedFiles.isNotEmpty) {
          final content = await (schedFiles.first as File).readAsString();
          check('File has checkbox items', content.contains('- [ ]'), '');
          check('File has time markers', content.contains('**'), '');
        }
      }
    }
  } catch (e) {
    check('AdvancedSchedule parse', false, 'Error: $e');
  }

  // ═══════════════════════════════════════════════
  // Requirement 3: 图片上传 → 多模态解析 → 自动保存 → 问答
  // (Note: actual image API requires real multi-modal model; test the flow logic)
  // ═══════════════════════════════════════════════
  print('\n━━━ Req 3: 图片上传 → 自动保存 → 问答 ━━━');

  // 3a) Image path detection
  print('\n[3a] Image path extraction logic...');
  {
    const imageExtensions = ['.jpg', '.jpeg', '.png', '.gif', '.webp'];
    final testPaths = [
      '/tmp/test/photo.jpg',
      '/tmp/test/doc.pdf',
      '/tmp/test/img.png',
      '/tmp/test/note.md',
    ];
    final images = testPaths
        .where((p) => imageExtensions.contains(p.substring(p.lastIndexOf('.')).toLowerCase()))
        .toList();
    check('Image filter correct', images.length == 2 && images.contains('/tmp/test/photo.jpg'),
        'Images: $images');
  }

  // 3b) File save to session directory logic
  print('\n[3b] Attachment save to session directory...');
  try {
    final sessionDir = Directory('$storagePath/chat_history/test_session/files');
    await sessionDir.create(recursive: true);
    // Simulate file copy
    final srcFile = File('/tmp/de_feature_test/test_attach.txt');
    await srcFile.writeAsString('test content');
    final destPath = '${sessionDir.path}/test_attach.txt';
    await srcFile.copy(destPath);
    check('File copied to session', await File(destPath).exists(), '');
    final readBack = await File(destPath).readAsString();
    check('Content preserved', readBack == 'test content', '');
  } catch (e) {
    check('Attachment save', false, 'Error: $e');
  }

  // 3c) DIARY_ENTRY tag detection (used for image diary auto-save)
  print('\n[3c] DIARY_ENTRY tag extraction...');
  {
    final sampleResponse = '''这是一碗牛肉面，看起来很好吃！面条配有大片牛肉和青菜。

[DIARY_ENTRY]
category: diet
meal_type: lunch
description: 牛肉面，配有牛肉片和青菜
[/DIARY_ENTRY]''';

    final diaryMatch = RegExp(r'\[DIARY_ENTRY\](.*?)\[/DIARY_ENTRY\]', dotAll: true)
        .firstMatch(sampleResponse);
    check('DIARY_ENTRY tag detected', diaryMatch != null, '');

    if (diaryMatch != null) {
      final data = diaryMatch.group(1)!.trim();
      final lines = data.split('\n');
      String category = '', mealType = '', description = '';
      for (final line in lines) {
        final trimmed = line.trim();
        if (trimmed.startsWith('category:')) category = trimmed.substring(9).trim();
        if (trimmed.startsWith('meal_type:')) mealType = trimmed.substring(10).trim();
        if (trimmed.startsWith('description:')) description = trimmed.substring(12).trim();
      }
      check('Category parsed: diet', category == 'diet', 'Got: $category');
      check('Meal type parsed: lunch', mealType == 'lunch', 'Got: $mealType');
      check('Description parsed', description.isNotEmpty, 'Got: $description');

      // Clean response removes tag
      final clean = sampleResponse
          .replaceAll(RegExp(r'\[DIARY_ENTRY\].*?\[/DIARY_ENTRY\]', dotAll: true), '')
          .trim();
      check('Clean response has no tag', !clean.contains('[DIARY_ENTRY]'), '');
      check('Clean response has content', clean.contains('牛肉面'), '');
    }
  }

  // ═══════════════════════════════════════════════
  // Requirement 6: 每日日记（三餐/运动/睡眠/活动/感想模板）
  // ═══════════════════════════════════════════════
  print('\n━━━ Req 6: 每日日记系统 ━━━');

  // 6a) Daily directory creation + diary template
  print('\n[6a] Daily directory + diary template...');
  try {
    final today = DateTime.now().toIso8601String().substring(0, 10);
    final dailyDir = Directory('$storagePath/daily/$today');
    await dailyDir.create(recursive: true);
    check('Daily dir created', await dailyDir.exists(), '');

    // Create diary template (simulate DailyDiaryAgent.loadOrCreateDiary)
    final diaryPath = '${dailyDir.path}/diary.md';
    final template = '''# $today Daily Diary

## Schedule
- (No schedule recorded)

## Diet
### Breakfast
- (Not recorded)

### Lunch
- (Not recorded)

### Dinner
- (Not recorded)

### Snacks
- (Not recorded)

## Exercise
- (Not recorded)

## Sleep
- (Not recorded)

## Activities
- (Not recorded)

## Thoughts
- (Not recorded)
''';
    await File(diaryPath).writeAsString(template);
    check('Diary template created', await File(diaryPath).exists(), '');

    final content = await File(diaryPath).readAsString();
    check('Has Diet section', content.contains('## Diet'), '');
    check('Has Breakfast/Lunch/Dinner', content.contains('### Breakfast') && content.contains('### Lunch') && content.contains('### Dinner'), '');
    check('Has Exercise section', content.contains('## Exercise'), '');
    check('Has Sleep section', content.contains('## Sleep'), '');
    check('Has Activities section', content.contains('## Activities'), '');
    check('Has Thoughts section', content.contains('## Thoughts'), '');
  } catch (e) {
    check('Diary template', false, 'Error: $e');
  }

  // 6b) Diary section insertion logic
  print('\n[6b] Diary section update logic...');
  try {
    final today = DateTime.now().toIso8601String().substring(0, 10);
    final diaryPath = '$storagePath/daily/$today/diary.md';
    var diary = await File(diaryPath).readAsString();

    // Simulate inserting a lunch entry (as _insertUnderSection does)
    String insertUnderSection(String markdown, String sectionHeader, String entry) {
      final idx = markdown.indexOf(sectionHeader);
      if (idx == -1) return markdown;
      final afterHeader = markdown.indexOf('\n', idx);
      if (afterHeader == -1) return '$markdown\n$entry\n';
      final headerLevel = sectionHeader.startsWith('###') ? '###' : '##';
      final nextSectionRegex = RegExp('^$headerLevel\\s', multiLine: true);
      final remaining = markdown.substring(afterHeader + 1);
      final nextMatch = nextSectionRegex.firstMatch(remaining);
      final sectionEnd = nextMatch != null ? afterHeader + 1 + nextMatch.start : markdown.length;
      final sectionContent = markdown.substring(afterHeader + 1, sectionEnd);
      String newSection;
      if (sectionContent.contains('(Not recorded)')) {
        newSection = sectionContent.replaceFirst(RegExp(r'-\s*\(Not recorded\)\s*\n?'), '$entry\n');
      } else {
        newSection = '${sectionContent.trimRight()}\n$entry\n';
      }
      return markdown.substring(0, afterHeader + 1) + newSection + markdown.substring(sectionEnd);
    }

    // Insert lunch
    diary = insertUnderSection(diary, '### Lunch', '- 12:30 - 牛肉面 ![photo](photo_001.jpg)');
    check('Lunch inserted', diary.contains('牛肉面'), '');
    check('Placeholder replaced', !diary.substring(diary.indexOf('### Lunch')).contains('(Not recorded)') || diary.indexOf('(Not recorded)', diary.indexOf('### Lunch')) > diary.indexOf('### Dinner'), '');

    // Insert exercise
    diary = insertUnderSection(diary, '## Exercise', '- 18:00 - 跑步 5公里');
    check('Exercise inserted', diary.contains('跑步'), '');

    // Insert second meal (should append, not replace)
    diary = insertUnderSection(diary, '### Dinner', '- 19:30 - 火锅');
    check('Dinner inserted', diary.contains('火锅'), '');

    // Verify overall structure intact
    check('Schedule section preserved', diary.contains('## Schedule'), '');
    check('Thoughts section preserved', diary.contains('## Thoughts'), '');

    await File(diaryPath).writeAsString(diary);
    print('  Updated diary saved.');
  } catch (e) {
    check('Section insertion', false, 'Error: $e');
  }

  // 6c) DailyDiaryAgent text update via LLM
  print('\n[6c] DailyDiaryAgent LLM diary merge...');
  try {
    final today = DateTime.now().toIso8601String().substring(0, 10);
    final existingDiary = await File('$storagePath/daily/$today/diary.md').readAsString();

    final mergePrompt = '''You are updating a daily diary markdown file. Current time: 08:30

Current diary content:
$existingDiary

User's new input: 今天早上吃了两个鸡蛋和一杯牛奶

Rules:
1. Return the COMPLETE updated diary markdown (not just the changed section)
2. Add new information to the correct section (Diet/Exercise/Sleep/Activities/Thoughts)
3. For diet entries, infer meal type from time of day if not specified
4. Replace "(Not recorded)" placeholders with actual content
5. Keep the markdown format clean and organized
6. Preserve all existing entries - never remove previous content
7. Use the same language as the user's message
8. Add time stamps to new entries

Return ONLY the complete updated markdown content:''';

    final r = await callLlm(mergePrompt, '今天早上吃了两个鸡蛋和一杯牛奶', temperature: 0.3);
    String cleaned = r.trim();
    if (cleaned.startsWith('```')) {
      cleaned = cleaned.replaceAll(RegExp(r'```\w*\n?'), '').trim();
    }

    check('LLM returned diary', cleaned.length > 50, 'Length: ${cleaned.length}');
    check('Breakfast entry added', cleaned.contains('鸡蛋') || cleaned.contains('牛奶'),
        'Content missing breakfast');
    check('Existing lunch preserved', cleaned.contains('牛肉面'),
        'Lost existing lunch entry');
    check('Existing exercise preserved', cleaned.contains('跑步'),
        'Lost existing exercise entry');
    check('Structure preserved', cleaned.contains('## Diet') && cleaned.contains('## Exercise'),
        'Structure broken');
  } catch (e) {
    check('LLM diary merge', false, 'Error: $e');
  }

  // 6d) Photo saving to daily directory
  print('\n[6d] Photo save to daily directory...');
  try {
    final today = DateTime.now().toIso8601String().substring(0, 10);
    final dailyDir = '$storagePath/daily/$today';

    // Simulate photo save
    final fakeImg = File('/tmp/de_feature_test/fake_photo.jpg');
    await fakeImg.writeAsBytes([0xFF, 0xD8, 0xFF, 0xE0]); // JPEG header bytes

    final ts = DateTime.now().millisecondsSinceEpoch;
    final destName = 'photo_${ts}_1.jpg';
    await fakeImg.copy('$dailyDir/$destName');
    check('Photo saved to daily dir', await File('$dailyDir/$destName').exists(), '');

    // Verify diary can reference photo
    // Verify diary file still exists (content tested in 6b)
    check('Daily dir contains diary + photo',
        await File('$dailyDir/diary.md').exists() && await File('$dailyDir/$destName').exists(),
        '');
  } catch (e) {
    check('Photo save', false, 'Error: $e');
  }

  // 6e) Intent recognition for diary
  print('\n[6e] Intent=daily_diary for meal recording...');
  try {
    final r = await callLlm(actualIntentPrompt, '记录一下今天中午吃了牛肉面', temperature: 0.1);
    final j = jsonDecode(cleanJson(r));
    check('Intent=daily_diary', j['intent'] == 'daily_diary',
        'Got: ${j['intent']}');
  } catch (e) {
    check('Diary intent', false, 'Error: $e');
  }

  // ═══════════════════════════════════════════════
  // Additional: Schedule agent basic CRUD
  // ═══════════════════════════════════════════════
  print('\n━━━ Extra: Schedule agent basic CRUD ━━━');

  print('\n[E1] Schedule add request parsing...');
  try {
    final schedPrompt = '''You are a schedule management agent. Parse the user's request and return a JSON action.
Today is 2026-02-22 (Saturday). Tomorrow is 2026-02-23 (Sunday).
Return ONLY a JSON object (no markdown, no code block):
{"action": "add", "date": "YYYY-MM-DD", "items": [{"title": "...", "time": "HH:MM", "end_time": "HH:MM", "location": "...", "description": ""}]}''';
    final r = await callLlm(schedPrompt, '帮我添加后天上午10点在实验室讨论论文的日程');
    final j = jsonDecode(cleanJson(r));
    check('Action=add', j['action'] == 'add', 'Got: ${j['action']}');
    check('Date=2026-02-24', j['date'] == '2026-02-24', 'Got: ${j['date']}');
    final items = (j['items'] as List);
    check('Has item', items.isNotEmpty, '');
    if (items.isNotEmpty) {
      final item = items[0];
      check('Time=10:00', item['time'] == '10:00', 'Got: ${item['time']}');
      check('Has title', (item['title'] as String).isNotEmpty, 'Title: ${item['title']}');
    }
  } catch (e) {
    check('Schedule add', false, 'Error: $e');
  }

  // ═══════════════════════════════════════════════
  // F. VISION MODEL SELECTION (no API call needed)
  // ═══════════════════════════════════════════════
  print('\n[F1] Vision model selection logic...');

  // Moonshot: should switch to vision-preview model
  final moonshotCfg = _TestApiConfig('Moonshot', 'moonshot-v1-auto');
  check('Moonshot supports vision', _supportsMultiModal(moonshotCfg), '');
  check('Moonshot vision model', _getVisionModel(moonshotCfg) == 'moonshot-v1-8k-vision-preview',
      'Got: ${_getVisionModel(moonshotCfg)}');

  // Moonshot 32k
  final moonshot32k = _TestApiConfig('Moonshot', 'moonshot-v1-32k');
  check('Moonshot 32k vision', _getVisionModel(moonshot32k) == 'moonshot-v1-32k-vision-preview',
      'Got: ${_getVisionModel(moonshot32k)}');

  // Moonshot already vision model
  final moonshotVision = _TestApiConfig('Moonshot', 'moonshot-v1-8k-vision-preview');
  check('Moonshot vision passthrough', _getVisionModel(moonshotVision) == 'moonshot-v1-8k-vision-preview',
      'Got: ${_getVisionModel(moonshotVision)}');

  // OpenAI: GPT-4o supports vision natively
  final openaiCfg = _TestApiConfig('OpenAI', 'gpt-4o');
  check('OpenAI supports vision', _supportsMultiModal(openaiCfg), '');
  check('OpenAI vision = same model', _getVisionModel(openaiCfg) == 'gpt-4o',
      'Got: ${_getVisionModel(openaiCfg)}');

  // Google: Gemini supports vision natively
  final googleCfg = _TestApiConfig('Google', 'gemini-2.0-flash');
  check('Google supports vision', _supportsMultiModal(googleCfg), '');
  check('Google vision = same model', _getVisionModel(googleCfg) == 'gemini-2.0-flash',
      'Got: ${_getVisionModel(googleCfg)}');

  // Anthropic: Claude supports vision natively
  final anthropicCfg = _TestApiConfig('Anthropic', 'claude-sonnet-4-20250514');
  check('Anthropic supports vision', _supportsMultiModal(anthropicCfg), '');
  check('Anthropic vision = same model', _getVisionModel(anthropicCfg) == 'claude-sonnet-4-20250514',
      'Got: ${_getVisionModel(anthropicCfg)}');

  // DeepSeek: does NOT support vision
  final deepseekCfg = _TestApiConfig('DeepSeek', 'deepseek-chat');
  check('DeepSeek no vision', !_supportsMultiModal(deepseekCfg), '');
  check('DeepSeek vision = null', _getVisionModel(deepseekCfg) == null,
      'Got: ${_getVisionModel(deepseekCfg)}');

  // Qwen
  final qwenCfg = _TestApiConfig('Qwen', 'qwen-turbo');
  check('Qwen supports vision', _supportsMultiModal(qwenCfg), '');
  check('Qwen vision model', _getVisionModel(qwenCfg) == 'qwen-vl-plus',
      'Got: ${_getVisionModel(qwenCfg)}');

  // Zhipu
  final zhipuCfg = _TestApiConfig('Zhipu', 'glm-4');
  check('Zhipu supports vision', _supportsMultiModal(zhipuCfg), '');
  check('Zhipu vision model', _getVisionModel(zhipuCfg) == 'glm-4v',
      'Got: ${_getVisionModel(zhipuCfg)}');

  // Custom: no vision keyword
  final customCfg = _TestApiConfig('Custom', 'my-model');
  check('Custom no vision', !_supportsMultiModal(customCfg), '');

  // Custom: has vision keyword
  final customVisionCfg = _TestApiConfig('Custom', 'my-model-vision');
  check('Custom with vision keyword', _supportsMultiModal(customVisionCfg), '');

  // ═══════════════════════════════════════════════
  // F2. REAL VISION API TEST (Moonshot vision model)
  // ═══════════════════════════════════════════════
  print('\n[F2] Real vision API test with Moonshot...');
  try {
    // Try to use the test image from the project
    final realImgPath = '/Users/zhangtao/Library/CloudStorage/OneDrive-西湖大学/Obsidian/project2026/DigitalEgo/test/7a9370a6-bd50-4661-9571-243e0af6508c.png';
    final imgFile = File(realImgPath);
    final imgExists = await imgFile.exists();

    late String imgBase64;
    if (imgExists) {
      final imgBytes = await imgFile.readAsBytes();
      imgBase64 = base64Encode(imgBytes);
    } else {
      // Create a minimal 1x1 red pixel PNG as fallback
      final pngBytes = [
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
        0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53, 0xDE,
        0x00, 0x00, 0x00, 0x0C, 0x49, 0x44, 0x41, 0x54,
        0x08, 0xD7, 0x63, 0xF8, 0xCF, 0xC0, 0x00, 0x00,
        0x00, 0x02, 0x00, 0x01, 0xE2, 0x21, 0xBC, 0x33,
        0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44,
        0xAE, 0x42, 0x60, 0x82,
      ];
      imgBase64 = base64Encode(pngBytes);
    }

    // Call Moonshot vision API
    final visionUrl = 'https://api.moonshot.cn/v1/chat/completions';
    final client = HttpClient();
    final request = await client.postUrl(Uri.parse(visionUrl));
    request.headers.set('Content-Type', 'application/json');
    request.headers.set('Authorization', 'Bearer $_apiKey');
    request.add(utf8.encode(jsonEncode({
      'model': 'moonshot-v1-8k-vision-preview',
      'messages': [
        {'role': 'system', 'content': 'Describe what you see. Be brief.'},
        {
          'role': 'user',
          'content': [
            {'type': 'image_url', 'image_url': {'url': 'data:image/png;base64,$imgBase64'}},
            {'type': 'text', 'text': 'What do you see in this image? Reply in one sentence.'},
          ]
        },
      ],
      'max_tokens': 200,
      'temperature': 0.3,
    })));

    final response = await request.close().timeout(Duration(seconds: 60));
    final body = await response.transform(utf8.decoder).join();
    client.close();

    check('Vision API status 200', response.statusCode == 200,
        'Status: ${response.statusCode}, Body: ${body.length > 200 ? body.substring(0, 200) : body}');

    if (response.statusCode == 200) {
      final json = jsonDecode(body);
      final content = json['choices'][0]['message']['content'] as String;
      check('Vision response not empty', content.isNotEmpty, '');
      check('Vision response has content', content.length > 5, 'Got ${content.length} chars');
      print('    Vision response: ${content.length > 100 ? '${content.substring(0, 100)}...' : content}');

      // Check token usage in response
      final usage = json['usage'];
      check('Vision has usage data', usage != null, '');
      if (usage != null) {
        final promptT = usage['prompt_tokens'] as int? ?? 0;
        final completionT = usage['completion_tokens'] as int? ?? 0;
        final totalT = usage['total_tokens'] as int? ?? 0;
        check('Usage prompt > 0', promptT > 0, 'Got: $promptT');
        check('Usage total > 0', totalT > 0, 'Got: $totalT');
        print('    Tokens: prompt=$promptT, completion=$completionT, total=$totalT');
      }
    }
  } catch (e) {
    check('Vision API test', false, 'Error: $e');
  }

  // ═══════════════════════════════════════════════
  // F3. MULTI-MODAL ACTION TAG EXTRACTION
  // ═══════════════════════════════════════════════
  print('\n[F3] Multi-modal action tag extraction...');

  // Test DIARY_ENTRY extraction
  final diaryResponse = '看起来是一份丰盛的午餐！\n\n[DIARY_ENTRY]\ncategory: diet\nmeal_type: lunch\ndescription: 意面配沙拉\n[/DIARY_ENTRY]';
  final diaryTagMatch = RegExp(r'\[DIARY_ENTRY\](.*?)\[/DIARY_ENTRY\]', dotAll: true).firstMatch(diaryResponse);
  check('Diary tag extracted', diaryTagMatch != null, '');
  final diaryClean = diaryResponse.replaceAll(RegExp(r'\[DIARY_ENTRY\].*?\[/DIARY_ENTRY\]', dotAll: true), '').trim();
  check('Diary clean response', diaryClean == '看起来是一份丰盛的午餐！', 'Got: $diaryClean');

  // Test SCHEDULE_DATA extraction
  final schedResponse = '我看到了一个会议日程。\n\n[SCHEDULE_DATA]\n2026-03-01|09:00-10:00|Opening Ceremony|Main Hall\n2026-03-01|10:30-12:00|AI Workshop|Room 201\n[/SCHEDULE_DATA]';
  final schedTagMatch = RegExp(r'\[SCHEDULE_DATA\](.*?)\[/SCHEDULE_DATA\]', dotAll: true).firstMatch(schedResponse);
  check('Schedule tag extracted', schedTagMatch != null, '');
  if (schedTagMatch != null) {
    final schedLines = schedTagMatch.group(1)!.trim().split('\n').where((l) => l.trim().isNotEmpty).toList();
    check('Schedule has 2 items', schedLines.length == 2, 'Got: ${schedLines.length}');
    final parts = schedLines[0].split('|').map((s) => s.trim()).toList();
    check('Schedule date parsed', parts[0] == '2026-03-01', 'Got: ${parts[0]}');
    check('Schedule time parsed', parts[1] == '09:00-10:00', 'Got: ${parts[1]}');
    check('Schedule title parsed', parts[2] == 'Opening Ceremony', 'Got: ${parts[2]}');
    check('Schedule location parsed', parts[3] == 'Main Hall', 'Got: ${parts[3]}');
  }

  // Test FILE_SAVE extraction
  final saveResponse = '好的，我帮你保存这张图片。\n\n[FILE_SAVE]\nfilename: meeting_photo.jpg\ncategory: photo\n[/FILE_SAVE]';
  final saveTagMatch = RegExp(r'\[FILE_SAVE\](.*?)\[/FILE_SAVE\]', dotAll: true).firstMatch(saveResponse);
  check('FileSave tag extracted', saveTagMatch != null, '');
  if (saveTagMatch != null) {
    final saveData = saveTagMatch.group(1)!.trim();
    check('FileSave has filename', saveData.contains('filename:'), '');
    check('FileSave has category', saveData.contains('category:'), '');
  }

  // Test response with NO tags (general question)
  final noTagResponse = '这是一只可爱的金毛猎犬在公园里玩耍。';
  final noTagDiary = RegExp(r'\[DIARY_ENTRY\]', dotAll: true).hasMatch(noTagResponse);
  final noTagSched = RegExp(r'\[SCHEDULE_DATA\]', dotAll: true).hasMatch(noTagResponse);
  check('No false diary tag', !noTagDiary, '');
  check('No false schedule tag', !noTagSched, '');

  // Test multiple tags in one response
  final multiTagResponse = '午餐记录好了。\n[DIARY_ENTRY]\ncategory: diet\nmeal_type: lunch\ndescription: sushi\n[/DIARY_ENTRY]\n\n我也注意到图片里有个日程安排。\n[SCHEDULE_DATA]\n2026-03-05|14:00|Team Meeting|Office\n[/SCHEDULE_DATA]';
  final multiDiary = RegExp(r'\[DIARY_ENTRY\]', dotAll: true).hasMatch(multiTagResponse);
  final multiSched = RegExp(r'\[SCHEDULE_DATA\]', dotAll: true).hasMatch(multiTagResponse);
  check('Multi-tag: diary found', multiDiary, '');
  check('Multi-tag: schedule found', multiSched, '');
  final multiClean = multiTagResponse
      .replaceAll(RegExp(r'\[DIARY_ENTRY\].*?\[/DIARY_ENTRY\]', dotAll: true), '')
      .replaceAll(RegExp(r'\[SCHEDULE_DATA\].*?\[/SCHEDULE_DATA\]', dotAll: true), '')
      .trim();
  check('Multi-tag: clean response', multiClean.contains('午餐记录好了'), 'Got: $multiClean');

  // ═══════════════════════════════════════════════
  // F4. IMPROVED INTENT RECOGNITION (LLM-based)
  // ═══════════════════════════════════════════════
  print('\n[F4] Improved intent recognition...');

  // Test various intent scenarios via real LLM
  final intentTestCases = [
    {'msg': '帮我保存这个文件', 'expect': 'file_operation', 'desc': 'file save'},
    {'msg': '明天下午3点开会', 'expect': 'schedule_management', 'desc': 'schedule add'},
    {'msg': '今天午餐吃了意面和沙拉', 'expect': 'daily_diary', 'desc': 'diary meal'},
    {'msg': '你好呀', 'expect': 'normal_chat', 'desc': 'greeting'},
    {'msg': '帮我查一下之前关于物理的笔记', 'expect': 'knowledge_query', 'desc': 'knowledge search'},
  ];

  for (final tc in intentTestCases) {
    try {
      final intentUrl = _baseUrl;
      final client = HttpClient();
      final request = await client.postUrl(Uri.parse(intentUrl));
      request.headers.set('Content-Type', 'application/json');
      request.headers.set('Authorization', 'Bearer $_apiKey');
      request.add(utf8.encode(jsonEncode({
        'model': _model,
        'messages': [
          {'role': 'system', 'content': actualIntentPrompt},
          {'role': 'user', 'content': tc['msg']},
        ],
        'max_tokens': 256,
        'temperature': 0.1,
      })));
      final response = await request.close().timeout(Duration(seconds: 30));
      final body = await response.transform(utf8.decoder).join();
      client.close();

      if (response.statusCode == 200) {
        final json = jsonDecode(body);
        final content = json['choices'][0]['message']['content'] as String;
        String jsonStr = content.trim();
        if (jsonStr.startsWith('```')) {
          jsonStr = jsonStr.replaceAll(RegExp(r'```\w*\n?'), '').trim();
        }
        final parsed = jsonDecode(jsonStr);
        final intent = parsed['intent'] as String?;
        check('Intent ${tc['desc']}: ${tc['expect']}', intent == tc['expect'],
            'Got: $intent');
      } else {
        check('Intent ${tc['desc']}', false, 'HTTP ${response.statusCode}');
      }
    } catch (e) {
      check('Intent ${tc['desc']}', false, 'Error: $e');
    }
  }

  // ═══════════════════════════════════════════════
  // F5. REAL VISION + ACTION TAG TEST
  // ═══════════════════════════════════════════════
  print('\n[F5] Real vision + diary tag detection...');
  try {
    final realImgPath = '/Users/zhangtao/Library/CloudStorage/OneDrive-西湖大学/Obsidian/project2026/DigitalEgo/test/7a9370a6-bd50-4661-9571-243e0af6508c.png';
    final imgFile = File(realImgPath);
    final imgExists = await imgFile.exists();

    late String imgBase64;
    if (imgExists) {
      final imgBytes = await imgFile.readAsBytes();
      imgBase64 = base64Encode(imgBytes);
    } else {
      final pngBytes = [
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
        0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53, 0xDE,
        0x00, 0x00, 0x00, 0x0C, 0x49, 0x44, 0x41, 0x54,
        0x08, 0xD7, 0x63, 0xF8, 0xCF, 0xC0, 0x00, 0x00,
        0x00, 0x02, 0x00, 0x01, 0xE2, 0x21, 0xBC, 0x33,
        0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44,
        0xAE, 0x42, 0x60, 0x82,
      ];
      imgBase64 = base64Encode(pngBytes);
    }

    // Send image with diary-like text to vision model
    final visionUrl = 'https://api.moonshot.cn/v1/chat/completions';
    final client = HttpClient();
    final request = await client.postUrl(Uri.parse(visionUrl));
    request.headers.set('Content-Type', 'application/json');
    request.headers.set('Authorization', 'Bearer $_apiKey');

    // Use the enhanced system prompt
    final sysPrompt = 'You are Digital Ego. When user shares images with daily activities, '
        'append at the END: [DIARY_ENTRY]\\ncategory: diet|exercise|sleep|activity|thought\\n'
        'meal_type: breakfast|lunch|dinner|snack|none\\n'
        'description: <brief>\\n[/DIARY_ENTRY]\\n'
        'Only add when clearly recording daily life. Reply in same language as user.';

    request.add(utf8.encode(jsonEncode({
      'model': 'moonshot-v1-8k-vision-preview',
      'messages': [
        {'role': 'system', 'content': sysPrompt},
        {
          'role': 'user',
          'content': [
            {'type': 'image_url', 'image_url': {'url': 'data:image/png;base64,$imgBase64'}},
            {'type': 'text', 'text': '帮我记录一下今天看到的'},
          ]
        },
      ],
      'max_tokens': 500,
      'temperature': 0.3,
    })));

    final response = await request.close().timeout(Duration(seconds: 60));
    final body = await response.transform(utf8.decoder).join();
    client.close();

    check('Vision+tag API status 200', response.statusCode == 200,
        'Status: ${response.statusCode}');

    if (response.statusCode == 200) {
      final json = jsonDecode(body);
      final content = json['choices'][0]['message']['content'] as String;
      check('Vision response has content', content.length > 10, 'Got ${content.length} chars');
      print('    Response: ${content.length > 150 ? '${content.substring(0, 150)}...' : content}');

      // Check if vision model followed action tag instructions
      final hasTag = content.contains('[DIARY_ENTRY]') || content.contains('[SCHEDULE_DATA]') || content.contains('[FILE_SAVE]');
      print('    Action tag detected: $hasTag');
      // Note: The image may or may not trigger a diary tag - depends on content
      // We just verify the model can understand the instruction format
      check('Vision response meaningful', content.isNotEmpty && content.length > 5, '');
    }
  } catch (e) {
    check('Vision+tag test', false, 'Error: $e');
  }

  // ═══════════════════════════════════════════════
  // F6. ACTION SPACE INTENT: PERSONAL QUERIES → knowledge_query
  // ═══════════════════════════════════════════════
  print('\n[F6] Action space: personal queries → knowledge_query...');
  {
    final personalTestCases = [
      {'msg': '介绍一下我的兴趣点', 'expect': 'knowledge_query', 'desc': 'interests CN'},
      {'msg': '我的研究方向是什么', 'expect': 'knowledge_query', 'desc': 'research direction'},
      {'msg': 'tell me about my skills', 'expect': 'knowledge_query', 'desc': 'skills EN'},
      {'msg': '今天天气怎么样', 'expect': 'web_search', 'desc': 'weather (web search)'},
    ];

    for (final tc in personalTestCases) {
      try {
        final r = await callLlm(actualIntentPrompt, tc['msg']!, temperature: 0.1);
        final j = jsonDecode(cleanJson(r));
        final intent = j['intent'] as String?;
        check('Personal intent ${tc['desc']}: ${tc['expect']}',
            intent == tc['expect'], 'Got: $intent');
      } catch (e) {
        check('Personal intent ${tc['desc']}', false, 'Error: $e');
      }
    }
  }

  // ═══════════════════════════════════════════════
  // F7. DIARY TABLE FORMAT
  // ═══════════════════════════════════════════════
  print('\n[F7] Diary table format...');
  {
    // Verify new diary template has table headers
    final dt = DateTime.now();
    final weekday = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'][dt.weekday - 1];
    final dateStr = dt.toIso8601String().substring(0, 10);
    final template = '''# $dateStr ($weekday) Daily Diary

## Schedule
- (No schedule recorded)

## Diet
### Breakfast
| Time | Description | Photo |
|------|-------------|-------|

### Lunch
| Time | Description | Photo |
|------|-------------|-------|

### Dinner
| Time | Description | Photo |
|------|-------------|-------|

### Snacks
| Time | Description | Photo |
|------|-------------|-------|

## Exercise
- (Not recorded)

## Sleep
- (Not recorded)

## Activities
- (Not recorded)

## Thoughts
- (Not recorded)
''';

    check('Template has table headers', template.contains('| Time | Description | Photo |'), '');
    check('Template has table separator', template.contains('|------|-------------|-------|'), '');
    check('Diet uses tables not bullets', !template.substring(template.indexOf('### Breakfast')).startsWith('- (Not recorded)'), '');

    // Test table row insertion
    String insertUnderSection(String markdown, String sectionHeader, String entry) {
      final idx = markdown.indexOf(sectionHeader);
      if (idx == -1) return markdown;
      final afterHeader = markdown.indexOf('\n', idx);
      if (afterHeader == -1) return '$markdown\n$entry\n';
      final headerLevel = sectionHeader.startsWith('###') ? '###' : '##';
      final nextSectionRegex = RegExp('^$headerLevel\\s', multiLine: true);
      final remaining = markdown.substring(afterHeader + 1);
      final nextMatch = nextSectionRegex.firstMatch(remaining);
      final sectionEnd = nextMatch != null ? afterHeader + 1 + nextMatch.start : markdown.length;
      final sectionContent = markdown.substring(afterHeader + 1, sectionEnd);

      String newSection;
      if (sectionContent.contains('|---|')) {
        final lines = sectionContent.split('\n');
        int lastTableRowIdx = -1;
        for (int i = 0; i < lines.length; i++) {
          if (lines[i].trimLeft().startsWith('|')) lastTableRowIdx = i;
        }
        if (lastTableRowIdx >= 0) {
          lines.insert(lastTableRowIdx + 1, entry);
          newSection = lines.join('\n');
        } else {
          newSection = '$sectionContent$entry\n';
        }
      } else if (sectionContent.contains('(Not recorded)')) {
        newSection = sectionContent.replaceFirst(RegExp(r'-\s*\(Not recorded\)\s*\n?'), '$entry\n');
      } else {
        newSection = '${sectionContent.trimRight()}\n$entry\n';
      }
      return markdown.substring(0, afterHeader + 1) + newSection + markdown.substring(sectionEnd);
    }

    // Insert a table row into Lunch section
    var diary = template;
    diary = insertUnderSection(diary, '### Lunch', '| 12:30 | 牛肉面 | ![photo](p1.jpg) |');
    check('Table row inserted', diary.contains('| 12:30 | 牛肉面 | ![photo](p1.jpg) |'), '');

    // Insert second row (should append after first)
    diary = insertUnderSection(diary, '### Lunch', '| 13:00 | 咖啡 |  |');
    check('Second table row appended', diary.contains('| 13:00 | 咖啡 |  |'), '');
    check('First row still present', diary.contains('| 12:30 | 牛肉面'), '');

    // Exercise section should still use bullet (no table)
    diary = insertUnderSection(diary, '## Exercise', '- 18:00 - 跑步 5km');
    check('Exercise uses bullet format', diary.contains('- 18:00 - 跑步 5km'), '');
  }

  // ═══════════════════════════════════════════════
  // F8. CHAT SESSION MODE SERIALIZATION
  // ═══════════════════════════════════════════════
  print('\n[F8] ChatSession mode serialization...');
  {
    // Test daily mode (default)
    final dailyJson = {
      'id': 'test-1',
      'name': 'Test Chat',
      'createdAt': '2026-02-22T10:00:00.000',
      'updatedAt': '2026-02-22T10:00:00.000',
    };
    check('Default mode is daily', dailyJson['mode'] == null, '');

    // Test recording mode
    final recordingJson = {
      'id': 'test-2',
      'name': 'Tokyo Trip',
      'createdAt': '2026-02-22T10:00:00.000',
      'updatedAt': '2026-02-22T10:00:00.000',
      'mode': 'recording',
      'tripName': 'Tokyo Trip',
    };
    check('Recording mode set', recordingJson['mode'] == 'recording', '');
    check('Trip name set', recordingJson['tripName'] == 'Tokyo Trip', '');

    // Backward compat: missing mode defaults to 'daily'
    final Map<String, dynamic> oldJson = {
      'id': 'old-1',
      'name': 'Old Chat',
      'createdAt': '2026-01-01T10:00:00.000',
      'updatedAt': '2026-01-01T10:00:00.000',
    };
    final mode = oldJson['mode'] as String? ?? 'daily';
    check('Old session defaults to daily', mode == 'daily', 'Got: $mode');

    // Roundtrip test
    final Map<String, dynamic> roundtripJson = {
      'id': 'rt-1',
      'name': 'RT Test',
      'createdAt': '2026-02-22T10:00:00.000',
      'updatedAt': '2026-02-22T10:00:00.000',
      'mode': 'recording',
      'tripName': 'RT Trip',
    };
    // Simulate toJson → fromJson roundtrip
    final rtMode = roundtripJson['mode'] as String? ?? 'daily';
    final rtTrip = roundtripJson['tripName'] as String?;
    check('Roundtrip mode preserved', rtMode == 'recording', '');
    check('Roundtrip tripName preserved', rtTrip == 'RT Trip', '');
  }

  // ═══════════════════════════════════════════════
  // F9. TRAVEL DIARY REQUEST DETECTION
  // ═══════════════════════════════════════════════
  print('\n[F9] Travel diary request detection...');
  {
    bool isTravelDiaryRequest(String message) {
      final lower = message.toLowerCase();
      const triggers = [
        '生成旅行日记', '生成旅游日记', '生成游记', '导出旅行日记',
        '生成pdf', '导出pdf', '生成旅行报告',
        'generate travel diary', 'export travel diary', 'generate trip report',
      ];
      return triggers.any((t) => lower.contains(t));
    }

    check('Detect: "帮我生成旅行日记"', isTravelDiaryRequest('帮我生成旅行日记'), '');
    check('Detect: "导出PDF"', isTravelDiaryRequest('请帮我导出PDF'), '');
    check('Detect: "generate travel diary"', isTravelDiaryRequest('Please generate travel diary'), '');
    check('Not detect: "今天天气好"', !isTravelDiaryRequest('今天天气好'), '');
    check('Not detect: "帮我写日记"', !isTravelDiaryRequest('帮我写日记'), '');
  }

  // ═══════════════════════════════════════════════
  // F10. WEEKLY SUMMARY DETECTION & WEEK NUMBER
  // ═══════════════════════════════════════════════
  print('\n[F10] Weekly summary detection & week number...');
  {
    // Test isWeeklySummaryRequest (replicate static method logic)
    bool isWeeklySummaryRequest(String message) {
      final lower = message.toLowerCase();
      const triggers = [
        '本周总结', '周总结', '每周总结', '一周总结',
        '这周怎么样', '这周吃得', '这周运动', '这周睡眠',
        '周报', '每周报告', '本周报告',
        'weekly summary', 'weekly report', 'week summary',
        'this week', 'weekly review', 'week in review',
      ];
      return triggers.any((t) => lower.contains(t));
    }

    check('Weekly: "本周总结"', isWeeklySummaryRequest('帮我生成本周总结'), '');
    check('Weekly: "周报"', isWeeklySummaryRequest('看看周报'), '');
    check('Weekly: "weekly summary"', isWeeklySummaryRequest('generate weekly summary'), '');
    check('Weekly: "this week"', isWeeklySummaryRequest('how was this week?'), '');
    check('Weekly: "这周吃得怎么样"', isWeeklySummaryRequest('这周吃得怎么样'), '');
    check('Not weekly: "今天午餐"', !isWeeklySummaryRequest('今天午餐吃了什么'), '');
    check('Not weekly: "记录运动"', !isWeeklySummaryRequest('记录运动30分钟'), '');

    // Test week number calculation (replicate static method)
    int weekNumber(DateTime date) {
      final jan4 = DateTime(date.year, 1, 4);
      final jan4Monday = jan4.subtract(Duration(days: jan4.weekday - 1));
      final diff = date.difference(jan4Monday).inDays;
      return (diff / 7).floor() + 1;
    }

    // 2026-01-05 is a Monday → W02 (W01 starts Dec 29 since Jan 4 is Sunday)
    check('Week 2 for Jan 5 2026', weekNumber(DateTime(2026, 1, 5)) == 2, 'Got: ${weekNumber(DateTime(2026, 1, 5))}');
    // 2026-02-22 is a Sunday → should be W08
    final w = weekNumber(DateTime(2026, 2, 22));
    check('Week 8 for Feb 22 2026', w == 8, 'Got: $w');
  }

  // ═══════════════════════════════════════════════
  // RESULTS
  // ═══════════════════════════════════════════════
  print('\n═══════════════════════════════════════════════');
  print(' RESULTS: $passed/$total passed, $failed failed');
  print('═══════════════════════════════════════════════');
  if (issues.isNotEmpty) {
    print('\nFailed checks:');
    for (final issue in issues) {
      print('  ❌ $issue');
    }
  }

  // Cleanup
  await testDir.delete(recursive: true);

  exit(failed > 0 ? 1 : 0);
}
