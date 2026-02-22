import 'dart:io';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'base_agent.dart';
import '../services/llm_service.dart';

/// Agent that manages daily diary entries and weekly summaries.
/// Handles text-only diary updates via Agent routing.
/// Image diary entries are handled by ChatProvider post-processing.
class DailyDiaryAgent extends BaseAgent {
  final LlmService? _llm;

  DailyDiaryAgent({required LlmService llm})
      : _llm = llm,
        super(
          name: 'Daily Diary',
          description: 'Records daily life activities and generates weekly summaries',
        );

  /// Lightweight constructor for post-processing (no LLM needed)
  DailyDiaryAgent._forPostProcess()
      : _llm = null,
        super(
          name: 'Daily Diary',
          description: 'Records daily life activities',
        );

  /// Factory for ChatProvider to use for diary file operations only
  static DailyDiaryAgent createForPostProcess() =>
      DailyDiaryAgent._forPostProcess();

  /// Detect weekly summary requests from user message
  static bool isWeeklySummaryRequest(String message) {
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

  @override
  Future<AgentResult> execute(AgentInput input) async {
    // Check if this is a weekly summary request
    final params = input.extraContext['params'] as Map<String, dynamic>?;
    final isWeekly = (params?['section'] == 'weekly_summary') ||
        isWeeklySummaryRequest(input.userMessage);

    if (isWeekly) {
      return _generateWeeklySummary(input);
    }

    final now = DateTime.now();
    final today = DateFormat('yyyy-MM-dd').format(now);
    final dailyDir = p.join(input.storagePath, 'daily', today);

    try {
      await Directory(dailyDir).create(recursive: true);

      final diaryPath = p.join(dailyDir, 'diary.md');
      final existingDiary = await loadOrCreateDiary(diaryPath, today);

      // Use LLM to intelligently update diary with text input
      final updatedDiary = await _updateDiaryWithLlm(
        existingDiary: existingDiary,
        userMessage: input.userMessage,
        chatHistory: input.chatHistory,
      );

      if (updatedDiary != null && updatedDiary != existingDiary) {
        await File(diaryPath).writeAsString(updatedDiary);
      }

      return AgentResult(
        message: '📔 Daily diary updated!\n\n`~/daily/$today/diary.md`',
        action: AgentAction(
          type: AgentActionType.diaryUpdate,
          filePath: diaryPath,
        ),
        metadata: {'date': today, 'daily_dir': dailyDir},
      );
    } catch (e) {
      return AgentResult(message: 'Diary error: $e');
    }
  }

  /// Load existing diary or create from template (public for post-processing)
  Future<String> loadOrCreateDiary(String diaryPath, String date) async {
    final file = File(diaryPath);
    if (await file.exists()) {
      return await file.readAsString();
    }

    final dt = DateTime.parse(date);
    final weekday = DateFormat('EEEE').format(dt);
    return '''# $date ($weekday) Daily Diary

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
  }

  /// Use LLM to merge text diary content into the diary file
  Future<String?> _updateDiaryWithLlm({
    required String existingDiary,
    required String userMessage,
    required List<Map<String, String>> chatHistory,
  }) async {
    if (_llm == null) return existingDiary;
    final llm = _llm;

    final timeStr = DateFormat('HH:mm').format(DateTime.now());

    // Include recent chat context for modification requests
    final recentContext = StringBuffer();
    if (chatHistory.length > 1) {
      final recent = chatHistory.length > 6
          ? chatHistory.sublist(chatHistory.length - 6)
          : chatHistory;
      for (final msg in recent) {
        recentContext.writeln('${msg['role']}: ${msg['content']}');
      }
    }

    final mergePrompt =
        '''You are updating a daily diary markdown file. Current time: $timeStr

Current diary content:
$existingDiary
${recentContext.isNotEmpty ? '\nRecent conversation context:\n$recentContext' : ''}
User's new input: $userMessage

Rules:
1. Return the COMPLETE updated diary markdown (not just the changed section)
2. Add new information to the correct section (Diet/Exercise/Sleep/Activities/Thoughts)
3. For diet entries, infer meal type from time of day if not specified
4. For diet entries, use markdown table rows: `| HH:MM | description | |`
5. For non-diet entries, use bullet format: `- HH:MM - description`
6. Keep the markdown format clean and organized
7. If the user asks to MODIFY/UPDATE/REPLACE an existing entry (修改/更新/换成/改为/替换), find the matching entry and update it IN PLACE. Do NOT add a duplicate — replace the old content with the new content.
8. If the user is adding NEW information, preserve all existing entries.
9. Use the same language as the user's message
10. Add time stamps to new entries

Return ONLY the complete updated markdown content:''';

    final response = await llm.chat(
      [
        {'role': 'user', 'content': mergePrompt}
      ],
      temperature: 0.3,
      maxTokens: 4096,
    );

    final result = response.trim();
    if (result.isEmpty || result.length < 20) {
      return existingDiary;
    }
    String cleaned = result;
    if (cleaned.startsWith('```')) {
      cleaned = cleaned.replaceAll(RegExp(r'```\w*\n?'), '').trim();
    }
    return cleaned;
  }

  /// Generate a weekly summary from the past 7 days of diary entries
  Future<AgentResult> _generateWeeklySummary(AgentInput input) async {
    final llm = _llm;
    if (llm == null) {
      return AgentResult(message: 'LLM not available for weekly summary.');
    }

    try {
      final now = DateTime.now();
      // Find the Monday of the current week
      final monday = now.subtract(Duration(days: now.weekday - 1));

      // Collect diary entries for Mon-Sun
      final diaryEntries = <String, String>{}; // date → content
      for (int i = 0; i < 7; i++) {
        final date = monday.add(Duration(days: i));
        if (date.isAfter(now)) break;
        final dateStr = DateFormat('yyyy-MM-dd').format(date);
        final diaryPath =
            p.join(input.storagePath, 'daily', dateStr, 'diary.md');
        final file = File(diaryPath);
        if (await file.exists()) {
          diaryEntries[dateStr] = await file.readAsString();
        }
      }

      if (diaryEntries.isEmpty) {
        return AgentResult(
          message: 'No diary entries found for this week. '
              'Start recording your daily activities and I can generate a weekly summary!',
        );
      }

      // Build the combined diary content
      final diaryText = StringBuffer();
      for (final entry in diaryEntries.entries) {
        diaryText.writeln('=== ${entry.key} ===');
        diaryText.writeln(entry.value);
        diaryText.writeln();
      }

      // Call LLM to generate summary
      final weekNum = _weekNumber(now);
      final weekLabel = '${now.year}-W${weekNum.toString().padLeft(2, '0')}';
      final mondayStr = DateFormat('yyyy-MM-dd').format(monday);
      final sundayStr = DateFormat('yyyy-MM-dd')
          .format(monday.add(const Duration(days: 6)));

      final summaryPrompt =
          '''You are a personal health & lifestyle assistant. Analyze the user's daily diary entries for this week and generate a comprehensive weekly summary.

Week: $weekLabel ($mondayStr to $sundayStr)
Days with diary entries: ${diaryEntries.keys.join(', ')}

--- DIARY ENTRIES ---
$diaryText
--- END ---

Generate a markdown weekly summary with these sections:

# Weekly Summary $weekLabel

## Overview
Brief overall assessment of the week.

## Diet Analysis
- Summary of eating patterns (what meals were recorded, variety, timing)
- Notable foods or patterns
- Suggestions for improvement

## Exercise Summary
- Activities recorded
- Frequency and duration
- Suggestions for improvement

## Sleep Analysis
- Sleep patterns observed
- Quality indicators
- Suggestions for improvement

## Activities & Highlights
- Notable activities and events

## Health Advice
- 3-5 specific, actionable recommendations based on THIS week's data
- Be encouraging but honest

Rules:
1. Base analysis ONLY on the actual diary data — do not invent data
2. If a category has no data, note it and encourage recording
3. Be warm and encouraging, not critical
4. Use the same language as the diary entries (likely Chinese)
5. Keep suggestions practical and specific
6. Return ONLY the markdown content''';

      final response = await llm.chat(
        [
          {'role': 'user', 'content': summaryPrompt}
        ],
        temperature: 0.5,
        maxTokens: 4096,
      );

      String summary = response.trim();
      if (summary.startsWith('```')) {
        summary = summary.replaceAll(RegExp(r'```\w*\n?'), '').trim();
      }

      // Save weekly summary file
      final weeklyDir = p.join(input.storagePath, 'daily', 'weekly');
      await Directory(weeklyDir).create(recursive: true);
      final summaryPath = p.join(weeklyDir, '$weekLabel.md');
      await File(summaryPath).writeAsString(summary);

      return AgentResult(
        message: '$summary\n\n---\n`~/daily/weekly/$weekLabel.md`',
        action: AgentAction(
          type: AgentActionType.diaryUpdate,
          filePath: summaryPath,
        ),
        metadata: {
          'type': 'weekly_summary',
          'week': weekLabel,
          'days_recorded': diaryEntries.length,
        },
      );
    } catch (e) {
      return AgentResult(message: 'Weekly summary error: $e');
    }
  }

  /// Calculate ISO week number
  static int _weekNumber(DateTime date) {
    // ISO 8601: week starts on Monday, W01 contains Jan 4
    final jan4 = DateTime(date.year, 1, 4);
    final jan4Monday = jan4.subtract(Duration(days: jan4.weekday - 1));
    final diff = date.difference(jan4Monday).inDays;
    return (diff / 7).floor() + 1;
  }
}
