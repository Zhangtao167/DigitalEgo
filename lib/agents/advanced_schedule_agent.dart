import 'dart:convert';
import 'dart:io';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:read_pdf_text/read_pdf_text.dart';
import 'base_agent.dart';
import '../services/llm_service.dart';

/// Advanced schedule agent that can parse PDF conference schedules
/// and intelligently create schedule items based on user interests.
class AdvancedScheduleAgent extends BaseAgent {
  final LlmService llm;

  AdvancedScheduleAgent({required this.llm})
      : super(
          name: 'Advanced Schedule',
          description: 'Smart schedule from PDF/documents',
        );

  @override
  Future<AgentResult> execute(AgentInput input) async {
    final pdfPaths = input.attachments
        .where((a) => a.toLowerCase().endsWith('.pdf'))
        .toList();

    if (pdfPaths.isEmpty) {
      return AgentResult(
        message: 'Please attach a PDF file (e.g., conference schedule) for me to analyze.',
      );
    }

    try {
      // Step 1: Extract text from PDF
      final pdfText = await _extractPdfText(pdfPaths.first);
      if (pdfText.trim().isEmpty) {
        return AgentResult(message: 'Could not extract text from the PDF. The file may be image-based.');
      }

      // Step 2: Load user profile/interests for personalization
      final profile = await _loadUserProfile(input.storagePath);

      // Step 3: Load existing schedule for conflict detection
      final schedulePath = p.join(input.storagePath, 'schedules');
      final existingSchedules = await _loadExistingSchedules(schedulePath);

      // Step 4: Ask LLM to analyze PDF and create schedule
      final result = await _analyzeAndSchedule(
        pdfText: pdfText,
        userMessage: input.userMessage,
        profile: profile,
        existingSchedules: existingSchedules,
        schedulePath: schedulePath,
      );

      return result;
    } catch (e) {
      return AgentResult(message: 'Advanced schedule error: $e');
    }
  }

  /// Extract text from a PDF file
  Future<String> _extractPdfText(String filePath) async {
    try {
      final pages = await ReadPdfText.getPDFtextPaginated(filePath);
      return pages.join('\n\n--- Page Break ---\n\n');
    } catch (e) {
      // Fallback: try reading as single text
      try {
        return await ReadPdfText.getPDFtext(filePath);
      } catch (_) {
        return '';
      }
    }
  }

  /// Load user profile for interest matching
  Future<String> _loadUserProfile(String storagePath) async {
    final profileDir = Directory(p.join(storagePath, 'profile'));
    if (!await profileDir.exists()) return '';

    final buffer = StringBuffer();
    final files = ['interests.md', 'skills.md', 'goals.md', 'basic_info.md'];
    for (final name in files) {
      final file = File(p.join(profileDir.path, name));
      if (await file.exists()) {
        final content = await file.readAsString();
        if (content.trim().isNotEmpty) {
          buffer.writeln('## ${name.replaceAll('.md', '').replaceAll('_', ' ')}');
          buffer.writeln(content);
          buffer.writeln();
        }
      }
    }
    return buffer.toString();
  }

  /// Load existing schedules for the next 7 days
  Future<String> _loadExistingSchedules(String schedulePath) async {
    final dir = Directory(schedulePath);
    if (!await dir.exists()) return '';

    final buffer = StringBuffer();
    final today = DateTime.now();
    for (int i = 0; i < 7; i++) {
      final date = today.add(Duration(days: i));
      final dateStr = DateFormat('yyyy-MM-dd').format(date);
      final file = File(p.join(schedulePath, '$dateStr.md'));
      if (await file.exists()) {
        buffer.writeln(await file.readAsString());
        buffer.writeln();
      }
    }
    return buffer.toString();
  }

  /// Use LLM to analyze PDF content and create schedule items
  Future<AgentResult> _analyzeAndSchedule({
    required String pdfText,
    required String userMessage,
    required String profile,
    required String existingSchedules,
    required String schedulePath,
  }) async {
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final weekday = DateFormat('EEEE').format(DateTime.now());

    // Truncate PDF text if too long (keep within token limits)
    final truncatedPdf =
        pdfText.length > 8000 ? '${pdfText.substring(0, 8000)}\n...(truncated)' : pdfText;

    final systemPrompt = '''You are an intelligent schedule planning assistant. Today is $today ($weekday).

Your task: Analyze the PDF content (conference/event schedule) and the user's request, then create personalized schedule items.

USER PROFILE (interests and background):
${profile.isEmpty ? "(No profile data yet)" : profile}

EXISTING SCHEDULES (next 7 days):
${existingSchedules.isEmpty ? "(No existing schedules)" : existingSchedules}

PDF CONTENT:
$truncatedPdf

INSTRUCTIONS:
1. Extract events/sessions from the PDF, strictly using ONLY the information explicitly stated in the PDF.
2. Match events to the user's interests, skills, and goals from their profile.
3. Create a prioritized schedule that avoids conflicts with existing items.
4. For each recommended event, explain briefly why it's relevant.
5. CRITICAL: Only fill in fields that have clear, explicit data in the PDF. If time, location, or end_time is NOT explicitly mentioned in the PDF, use empty string "". NEVER guess or fabricate information.
6. Use the exact time format from the PDF (e.g. "9:00", "14:00-14:20"). If a time range is given, put start time in "time" and end time in "end_time".

Respond with a JSON object (no markdown code blocks):
{
  "analysis": "<brief summary of what you found in the PDF>",
  "schedule_items": [
    {
      "date": "YYYY-MM-DD",
      "time": "HH:MM",
      "end_time": "HH:MM or empty string if unknown",
      "title": "<event title, use original language from PDF>",
      "location": "<room/venue from PDF, or empty string if not mentioned>",
      "description": "<why this is relevant + speaker name if available>",
      "priority": "<high|medium|low>"
    }
  ],
  "message": "<friendly summary for the user in their language>"
}''';

    final response = await llm.chat(
      [{'role': 'user', 'content': userMessage}],
      systemPrompt: systemPrompt,
      maxTokens: 4096,
      temperature: 0.3,
    );

    return await _processScheduleResponse(response, schedulePath);
  }

  /// Parse LLM response and write schedule files
  Future<AgentResult> _processScheduleResponse(
      String response, String schedulePath) async {
    try {
      String jsonStr = response.trim();
      if (jsonStr.startsWith('```')) {
        jsonStr = jsonStr.replaceAll(RegExp(r'```\w*\n?'), '').trim();
      }

      final jsonMatch = RegExp(r'\{[\s\S]*\}').firstMatch(jsonStr);
      if (jsonMatch == null) {
        return AgentResult(message: response);
      }

      final json = jsonDecode(jsonMatch.group(0)!) as Map<String, dynamic>;
      final items = json['schedule_items'] as List<dynamic>? ?? [];
      final message = json['message'] as String? ?? 'Schedule created.';

      if (items.isEmpty) {
        return AgentResult(message: message);
      }

      // Group items by date
      final byDate = <String, List<Map<String, dynamic>>>{};
      for (final item in items) {
        final date = item['date'] as String? ?? DateFormat('yyyy-MM-dd').format(DateTime.now());
        byDate.putIfAbsent(date, () => []);
        byDate[date]!.add(item as Map<String, dynamic>);
      }

      // Write schedule files
      final dir = Directory(schedulePath);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }

      final writtenFiles = <String>[];
      for (final entry in byDate.entries) {
        final date = entry.key;
        final dateItems = entry.value;

        // Load existing schedule for this date
        final file = File(p.join(schedulePath, '$date.md'));
        String existingContent = '';
        if (await file.exists()) {
          existingContent = await file.readAsString();
        }

        // Build new content
        final buffer = StringBuffer();
        if (existingContent.isEmpty) {
          final dt = DateTime.tryParse(date) ?? DateTime.now();
          final wd = DateFormat('EEEE').format(dt);
          buffer.writeln('# $date ($wd)');
          buffer.writeln();
        } else {
          // Keep existing content and append new items
          buffer.write(existingContent.trimRight());
          buffer.writeln();
        }

        // Sort by time
        dateItems.sort((a, b) =>
            (a['time'] as String? ?? '').compareTo(b['time'] as String? ?? ''));

        for (final item in dateItems) {
          final time = item['time'] as String? ?? '';
          final title = item['title'] as String? ?? 'Event';
          final location = item['location'] as String? ?? '';
          final desc = item['description'] as String? ?? '';
          final priority = item['priority'] as String? ?? 'medium';

          buffer.write('- [ ] ');
          if (time.isNotEmpty) buffer.write('**$time** ');
          buffer.write(title);
          if (priority == 'high') buffer.write(' ⭐');
          if (location.isNotEmpty) buffer.write(' 📍$location');
          buffer.writeln();
          if (desc.isNotEmpty) {
            buffer.writeln('  - $desc');
          }
        }

        await file.writeAsString(buffer.toString());
        writtenFiles.add(file.path);
      }

      final filesInfo =
          writtenFiles.map((f) => '`$f`').join('\n');

      return AgentResult(
        message: '$message\n\n📅 Updated schedule files:\n$filesInfo',
        action: AgentAction(
          type: AgentActionType.scheduleAdd,
          filePath: writtenFiles.first,
        ),
        metadata: {'written_files': writtenFiles},
      );
    } catch (e) {
      return AgentResult(message: 'Failed to process schedule: $e\n\nRaw response: $response');
    }
  }
}
