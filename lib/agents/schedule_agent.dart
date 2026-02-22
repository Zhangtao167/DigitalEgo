import 'dart:convert';
import 'dart:io';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'base_agent.dart';
import '../services/llm_service.dart';

class ScheduleAgent extends BaseAgent {
  final LlmService llm;

  ScheduleAgent({required this.llm})
      : super(
          name: 'Schedule Management',
          description: 'Manages daily schedules',
        );

  @override
  Future<AgentResult> execute(AgentInput input) async {
    final schedulePath = p.join(input.storagePath, 'schedules');
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());

    // Read current schedule for context
    String currentSchedule = '';
    final todayFile = File(p.join(schedulePath, '$today.md'));
    if (await todayFile.exists()) {
      currentSchedule = await todayFile.readAsString();
    }

    final systemPrompt = '''You are a schedule management assistant. Today is $today.
Schedule files are stored at: $schedulePath
Each day has one file named YYYY-MM-DD.md.

Current schedule for today:
${currentSchedule.isEmpty ? "(Empty - no schedule yet)" : currentSchedule}

Analyze the user's request and respond with a JSON object (no markdown code block):
{
  "action": "<add|update|delete|complete|query>",
  "date": "<YYYY-MM-DD>",
  "schedule_content": "<the full updated markdown content for the day's schedule file>",
  "message": "<human-readable response to user>"
}

Schedule file format (markdown):
# YYYY-MM-DD (Weekday)

- [ ] **HH:MM** Task title 📍Location
  - Description
- [ ] **09:00-10:30** Multi-hour event 📍Room
- [x] **HH:MM** Completed task

Rules:
- For "add": add new items to the schedule, keep existing items
- For "update": modify specific items
- For "delete": remove specific items
- For "complete": mark items as [x]
- For "query": just return current schedule info, schedule_content can be empty
- Always include the full file content in schedule_content (not just the changed items)
- Use 24-hour time format
- For events with duration, use range format: **09:00-10:30**''';

    try {
      final messages = <Map<String, String>>[];
      for (final msg in input.chatHistory.reversed.take(4).toList().reversed) {
        messages.add(msg);
      }
      messages.add({'role': 'user', 'content': input.userMessage});

      final response = await llm.chat(
        messages,
        systemPrompt: systemPrompt,
        temperature: 0.2,
      );

      return await _executeScheduleAction(response, schedulePath);
    } catch (e) {
      return AgentResult(message: 'Schedule error: $e');
    }
  }

  Future<AgentResult> _executeScheduleAction(
      String response, String schedulePath) async {
    try {
      String jsonStr = response.trim();
      if (jsonStr.startsWith('```')) {
        jsonStr = jsonStr.replaceAll(RegExp(r'```\w*\n?'), '').trim();
      }

      // Find JSON in response
      final jsonMatch = RegExp(r'\{[\s\S]*\}').firstMatch(jsonStr);
      if (jsonMatch == null) {
        return AgentResult(message: response);
      }

      final json = jsonDecode(jsonMatch.group(0)!) as Map<String, dynamic>;
      final action = json['action'] as String? ?? 'query';
      final date = json['date'] as String? ??
          DateFormat('yyyy-MM-dd').format(DateTime.now());
      final content = json['schedule_content'] as String? ?? '';
      final message = json['message'] as String? ?? 'Done.';

      if (action != 'query' && content.isNotEmpty) {
        final dir = Directory(schedulePath);
        if (!await dir.exists()) {
          await dir.create(recursive: true);
        }
        final file = File(p.join(schedulePath, '$date.md'));
        await file.writeAsString(content);

        return AgentResult(
          message: '$message\n\n📅 Schedule file: `${file.path}`',
          action: AgentAction(
            type: action == 'add'
                ? AgentActionType.scheduleAdd
                : action == 'delete'
                    ? AgentActionType.scheduleDelete
                    : AgentActionType.scheduleUpdate,
            filePath: file.path,
            content: content,
          ),
        );
      }

      return AgentResult(message: message);
    } catch (e) {
      return AgentResult(message: 'Failed to process schedule: $e');
    }
  }
}
