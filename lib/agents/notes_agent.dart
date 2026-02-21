import 'dart:convert';
import 'dart:io';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'base_agent.dart';
import '../services/llm_service.dart';

/// Agent that automatically creates and manages notes from conversation
class NotesAgent extends BaseAgent {
  final LlmService llm;

  /// Track the current active note file path within this session
  String? _activeNotePath;

  NotesAgent({required this.llm})
      : super(
          name: 'Auto Notes',
          description: 'Automatically creates and manages notes from conversation',
        );

  String get _notesDir => 'notes';

  @override
  Future<AgentResult> execute(AgentInput input) async {
    final notesPath = p.join(input.storagePath, _notesDir);

    // Ensure notes directory exists
    final dir = Directory(notesPath);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    try {
      // Determine if this is a new note or continuation
      final isNewNote = _isNewNoteRequest(input.userMessage);
      final isStopNote = _isStopNoteRequest(input.userMessage);

      if (isStopNote) {
        final result = _activeNotePath != null
            ? 'Notes saved to `$_activeNotePath`'
            : 'No active note session.';
        _activeNotePath = null;
        return AgentResult(
          message: '📝 Note-taking stopped. $result',
        );
      }

      if (isNewNote || _activeNotePath == null) {
        // Create a new note - ask LLM for topic and initial content
        return await _createNewNote(input, notesPath);
      } else {
        // Continue editing existing note
        return await _updateExistingNote(input);
      }
    } catch (e) {
      return AgentResult(message: 'Notes error: $e');
    }
  }

  Future<AgentResult> _createNewNote(
      AgentInput input, String notesPath) async {
    // Use LLM to determine note topic and generate initial content
    final systemPrompt = '''You are a note-taking assistant. The user wants to start a new note.
Based on the user's message and any attached files/images, create a well-organized markdown note.

Respond with JSON only (no markdown code block):
{
  "title": "<short descriptive title for the note file>",
  "content": "<the full markdown content of the note>"
}

Rules:
- Title should be concise, use underscores for spaces, no file extension
- Content should be well-structured markdown with headers, bullet points, etc.
- If the user provides specific content, organize and format it nicely
- If the user just says "start taking notes" without content, create a template note
- Include a timestamp header
- Content should be in the same language as the user's message''';

    final messages = <Map<String, String>>[];
    // Include recent context
    for (final msg in input.chatHistory.reversed.take(4).toList().reversed) {
      messages.add(msg);
    }

    String userContent = input.userMessage;
    if (input.attachments.isNotEmpty) {
      userContent +=
          '\n\nAttached files: ${input.attachments.map((a) => p.basename(a)).join(", ")}';
      // Try to read text file contents
      for (final attachment in input.attachments) {
        final ext = p.extension(attachment).toLowerCase();
        if (['.md', '.txt', '.json', '.csv'].contains(ext)) {
          try {
            final content = await File(attachment).readAsString();
            userContent += '\n\nContent of ${p.basename(attachment)}:\n$content';
          } catch (_) {}
        }
      }
    }
    messages.add({'role': 'user', 'content': userContent});

    final response = await llm.chat(
      messages,
      systemPrompt: systemPrompt,
      temperature: 0.3,
    );

    // Parse response
    String title;
    String content;
    try {
      String jsonStr = response.trim();
      if (jsonStr.startsWith('```')) {
        jsonStr = jsonStr.replaceAll(RegExp(r'```\w*\n?'), '').trim();
      }
      final jsonMatch = RegExp(r'\{[\s\S]*\}').firstMatch(jsonStr);
      if (jsonMatch != null) {
        final json = jsonDecode(jsonMatch.group(0)!) as Map<String, dynamic>;
        title = json['title'] as String? ?? _generateDefaultTitle();
        content = json['content'] as String? ?? '';
      } else {
        title = _generateDefaultTitle();
        content = response;
      }
    } catch (_) {
      title = _generateDefaultTitle();
      content = '# Note\n\n${input.userMessage}\n';
    }

    // Sanitize title for filename
    title = title
        .replaceAll(RegExp(r'[^\w\u4e00-\u9fff\-]'), '_')
        .replaceAll(RegExp(r'_+'), '_');

    final timestamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
    final fileName = '${timestamp}_$title.md';
    final filePath = p.join(notesPath, fileName);

    // Write the note
    await File(filePath).writeAsString(content);
    _activeNotePath = filePath;

    return AgentResult(
      message: '📝 New note created!\n\n'
          '**File:** `$filePath`\n\n'
          'Continue sending messages to add to this note. '
          'Say "stop notes" when finished.\n\n'
          '---\n$content',
      action: AgentAction(
        type: AgentActionType.noteCreate,
        filePath: filePath,
        content: content,
      ),
      metadata: {'active_note_path': filePath},
    );
  }

  Future<AgentResult> _updateExistingNote(AgentInput input) async {
    // Read current note content
    final file = File(_activeNotePath!);
    if (!await file.exists()) {
      _activeNotePath = null;
      return AgentResult(
        message: 'The active note file was deleted. Please start a new note.',
      );
    }

    final currentContent = await file.readAsString();

    // Use LLM to update the note
    final systemPrompt = '''You are a note-taking assistant. The user is adding to an existing note.

Current note content:
$currentContent

Based on the user's new message, update the note. You can:
- Add new sections or bullet points
- Update existing content
- Reorganize if needed

Respond with JSON only (no markdown code block):
{
  "updated_content": "<the FULL updated markdown content of the note>",
  "summary": "<brief description of what was changed>"
}

Rules:
- Return the COMPLETE updated note, not just the changes
- Preserve existing content and add to it
- Keep the note well-organized
- If user provides images/files, reference them in the note
- Content should be in the same language as the user's message''';

    final messages = <Map<String, String>>[];
    String userContent = input.userMessage;
    if (input.attachments.isNotEmpty) {
      userContent +=
          '\n\nAttached files: ${input.attachments.map((a) => p.basename(a)).join(", ")}';
      for (final attachment in input.attachments) {
        final ext = p.extension(attachment).toLowerCase();
        if (['.md', '.txt', '.json', '.csv'].contains(ext)) {
          try {
            final content = await File(attachment).readAsString();
            userContent +=
                '\n\nContent of ${p.basename(attachment)}:\n$content';
          } catch (_) {}
        }
      }
    }
    messages.add({'role': 'user', 'content': userContent});

    final response = await llm.chat(
      messages,
      systemPrompt: systemPrompt,
      temperature: 0.3,
    );

    // Parse response
    String updatedContent;
    String summary;
    try {
      String jsonStr = response.trim();
      if (jsonStr.startsWith('```')) {
        jsonStr = jsonStr.replaceAll(RegExp(r'```\w*\n?'), '').trim();
      }
      final jsonMatch = RegExp(r'\{[\s\S]*\}').firstMatch(jsonStr);
      if (jsonMatch != null) {
        final json = jsonDecode(jsonMatch.group(0)!) as Map<String, dynamic>;
        updatedContent = json['updated_content'] as String? ?? currentContent;
        summary = json['summary'] as String? ?? 'Note updated.';
      } else {
        // Append to existing content
        updatedContent = '$currentContent\n\n## New Entry\n\n$response';
        summary = 'Appended new content.';
      }
    } catch (_) {
      updatedContent =
          '$currentContent\n\n## ${DateFormat('HH:mm').format(DateTime.now())}\n\n${input.userMessage}\n';
      summary = 'Appended user message.';
    }

    // Write updated content
    await file.writeAsString(updatedContent);

    return AgentResult(
      message: '📝 Note updated: $summary\n\n'
          '**File:** `$_activeNotePath`\n\n'
          'Continue adding or say "stop notes" when finished.',
      action: AgentAction(
        type: AgentActionType.noteUpdate,
        filePath: _activeNotePath!,
        content: updatedContent,
      ),
      metadata: {'active_note_path': _activeNotePath},
    );
  }

  bool _isNewNoteRequest(String message) {
    final lower = message.toLowerCase();
    final patterns = [
      '开始记笔记',
      '新笔记',
      '创建笔记',
      '开始笔记',
      '记一下',
      'start note',
      'new note',
      'create note',
      'start taking notes',
      'begin note',
    ];
    return patterns.any((p) => lower.contains(p));
  }

  bool _isStopNoteRequest(String message) {
    final lower = message.toLowerCase();
    final patterns = [
      '停止记笔记',
      '结束笔记',
      '保存笔记',
      '笔记结束',
      'stop note',
      'end note',
      'finish note',
      'save note',
      'done taking notes',
      'stop taking notes',
    ];
    return patterns.any((p) => lower.contains(p));
  }

  String _generateDefaultTitle() {
    return 'note_${DateFormat('yyyyMMdd').format(DateTime.now())}';
  }
}
