import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'base_agent.dart';
import '../services/llm_service.dart';

/// Agent that automatically extracts and updates personal information
/// from conversations into structured profile markdown files.
class PersonalInfoAgent extends BaseAgent {
  final LlmService llm;

  PersonalInfoAgent({required this.llm})
      : super(
          name: 'Personal Info',
          description:
              'Automatically updates personal profile from conversations',
        );

  static const _profileDir = 'profile';
  static const _profileFiles = {
    'basic_info.md': 'Basic Info (name, age, gender, occupation, education)',
    'personality.md': 'Personality traits, MBTI, values, beliefs',
    'interests.md': 'Hobbies, interests, preferences',
    'skills.md': 'Skills, abilities, expertise, resources',
    'experiences.md': 'Life experiences, memories, milestones',
    'health.md': 'Health status, habits, fitness',
    'goals.md': 'Goals, plans, aspirations',
    'relationships.md': 'Relationships, social connections',
  };

  @override
  Future<AgentResult> execute(AgentInput input) async {
    try {
      return await _analyzeAndUpdate(input);
    } catch (e) {
      return AgentResult(message: 'Personal info update error: $e');
    }
  }

  /// Analyze a conversation for personal information and update profile files
  Future<AgentResult> analyzeConversation(
    List<Map<String, String>> conversation,
    String storagePath,
  ) async {
    try {
      final input = AgentInput(
        userMessage: conversation.last['content'] ?? '',
        chatHistory: conversation,
        storagePath: storagePath,
      );
      return await _analyzeAndUpdate(input);
    } catch (e) {
      return AgentResult(message: 'Personal info analysis error: $e');
    }
  }

  Future<AgentResult> _analyzeAndUpdate(AgentInput input) async {
    final profilePath = p.join(input.storagePath, _profileDir);
    await Directory(profilePath).create(recursive: true);

    // Step 1: Extract personal info from the conversation
    final extraction = await _extractPersonalInfo(input);
    if (extraction == null || extraction.isEmpty) {
      return AgentResult(
        message: 'No personal information found to update.',
        metadata: {'updated': false},
      );
    }

    // Step 2: For each category that has new info, read existing file and update
    final updatedFiles = <String>[];
    for (final entry in extraction.entries) {
      final fileName = entry.key;
      final newInfo = entry.value;
      if (newInfo.isEmpty) continue;

      final filePath = p.join(profilePath, fileName);
      final file = File(filePath);
      String existingContent = '';
      if (await file.exists()) {
        existingContent = await file.readAsString();
      }

      final updatedContent =
          await _mergeProfileInfo(fileName, existingContent, newInfo);
      if (updatedContent != null && updatedContent != existingContent) {
        await file.writeAsString(updatedContent);
        updatedFiles.add(fileName);
      }
    }

    if (updatedFiles.isEmpty) {
      return AgentResult(
        message: 'Profile is already up to date.',
        metadata: {'updated': false},
      );
    }

    final fileList = updatedFiles.map((f) => '`~/$_profileDir/$f`').join(', ');
    return AgentResult(
      message: 'Updated personal profile: $fileList',
      action: AgentAction(
        type: AgentActionType.profileUpdate,
        filePath: profilePath,
      ),
      metadata: {'updated': true, 'files': updatedFiles},
    );
  }

  Future<Map<String, String>?> _extractPersonalInfo(AgentInput input) async {
    final recentChat = input.chatHistory.length > 10
        ? input.chatHistory.sublist(input.chatHistory.length - 10)
        : input.chatHistory;

    final conversationText = StringBuffer();
    for (final msg in recentChat) {
      conversationText.writeln('${msg['role']}: ${msg['content']}');
    }
    conversationText.writeln('user: ${input.userMessage}');

    final extractPrompt = '''Analyze this conversation and extract any personal information the user revealed about themselves.

Conversation:
$conversationText

Available profile categories and their file names:
${_profileFiles.entries.map((e) => '- ${e.key}: ${e.value}').join('\n')}

Return a JSON object where keys are file names and values are the new information to add.
Only include categories where you found NEW concrete personal information.
If no personal information is found, return an empty object {}.

Example:
{"basic_info.md": "- Occupation: PhD student at Westlake University", "interests.md": "- Enjoys hiking and photography"}

Return ONLY the JSON object, no markdown code blocks:''';

    final response = await llm.chat(
      [
        {'role': 'user', 'content': extractPrompt}
      ],
      temperature: 0.1,
      maxTokens: 1024,
    );

    try {
      String jsonStr = response.trim();
      if (jsonStr.startsWith('```')) {
        jsonStr = jsonStr.replaceAll(RegExp(r'```\w*\n?'), '').trim();
      }
      final json = jsonDecode(jsonStr) as Map<String, dynamic>;
      return json.map((k, v) => MapEntry(k, v.toString()));
    } catch (_) {
      return null;
    }
  }

  Future<String?> _mergeProfileInfo(
    String fileName,
    String existingContent,
    String newInfo,
  ) async {
    final category = _profileFiles[fileName] ?? fileName;

    if (existingContent.isEmpty) {
      // Create new file with header
      final header = '# ${category.split('(').first.trim()}\n\n';
      return '$header$newInfo\n';
    }

    final mergePrompt = '''You are updating a personal profile markdown file.

Category: $category
File: $fileName

Current content:
$existingContent

New information to integrate:
$newInfo

Rules:
1. Merge the new information into the existing content
2. Do not duplicate information that already exists
3. If new info contradicts old info, update with the new info
4. Keep the markdown format clean and organized
5. Preserve all existing information unless explicitly contradicted
6. Return the COMPLETE updated file content

Return ONLY the updated markdown content, nothing else:''';

    final response = await llm.chat(
      [
        {'role': 'user', 'content': mergePrompt}
      ],
      temperature: 0.1,
      maxTokens: 2048,
    );

    final result = response.trim();
    // Guard: never overwrite with empty/trivial/no-op content
    if (result.isEmpty || result.length < 10) {
      return existingContent.isNotEmpty ? existingContent : null;
    }
    final lower = result.toLowerCase();
    const noOpPhrases = [
      'no update', 'no change', 'no new', 'already up to date',
      'nothing to update', 'no modification', 'unchanged',
      '没有更新', '无需更新', '没有新', '无变化', '已是最新',
    ];
    if (result.length < 50 && noOpPhrases.any((p) => lower.contains(p))) {
      return existingContent.isNotEmpty ? existingContent : null;
    }
    return result;
  }
}
