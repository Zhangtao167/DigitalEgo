import 'dart:convert';
import 'base_agent.dart';
import '../services/llm_service.dart';

class IntentRecognitionAgent extends BaseAgent {
  final LlmService llm;

  IntentRecognitionAgent({required this.llm})
      : super(
          name: 'Intent Recognition',
          description: 'Recognizes user intent from messages',
        );

  static const _systemPrompt = '''You are an intent recognition system. Analyze the user's message and determine the intent.

Respond ONLY with a JSON object (no markdown, no code block):
{
  "intent": "<one of: normal_chat, knowledge_query, web_search, file_operation, schedule_management, profile_update, note_taking>",
  "confidence": <0.0 to 1.0>,
  "reasoning": "<brief explanation>",
  "params": {<any extracted parameters>}
}

Intent definitions:
- normal_chat: General conversation, questions, greetings, or any query that doesn't fit other categories
- knowledge_query: Questions about the user's own files, notes, or personal knowledge base
- web_search: Questions that require current/external information from the internet
- file_operation: Creating, editing, deleting, moving, saving, or managing files (including saving uploaded files)
- schedule_management: Adding, modifying, querying, or deleting schedule items, calendar events, todos
- profile_update: Updating personal information, preferences, characteristics
- note_taking: When user says "start taking notes" or wants to create/edit notes from conversation

For file_operation, extract params like: {"action": "save/create/delete/move/edit", "target_hint": "..."}
For schedule_management, extract: {"action": "add/update/delete/query/complete", "date_hint": "...", "content_hint": "..."}
For note_taking, extract: {"action": "start/continue/stop", "topic_hint": "..."}''';

  @override
  Future<AgentResult> execute(AgentInput input) async {
    try {
      final messages = [
        {'role': 'user', 'content': input.userMessage},
      ];

      final response = await llm.chat(
        messages,
        systemPrompt: _systemPrompt,
        temperature: 0.1,
        maxTokens: 512,
      );

      final intentResult = _parseIntentResponse(response);
      return AgentResult(
        message: intentResult.reasoning,
        metadata: {
          'intent': intentResult.intent.name,
          'confidence': intentResult.confidence,
          'params': intentResult.params,
        },
      );
    } catch (e) {
      return AgentResult(
        message: 'Intent recognition failed: $e',
        metadata: {
          'intent': UserIntent.normalChat.name,
          'confidence': 0.5,
          'params': {},
        },
      );
    }
  }

  IntentResult _parseIntentResponse(String response) {
    try {
      // Try to extract JSON from the response
      String jsonStr = response.trim();

      // Remove markdown code block if present
      if (jsonStr.startsWith('```')) {
        jsonStr = jsonStr.replaceAll(RegExp(r'```\w*\n?'), '').trim();
      }

      final json = jsonDecode(jsonStr) as Map<String, dynamic>;
      final intentStr = json['intent'] as String? ?? 'normal_chat';
      final confidence = (json['confidence'] as num?)?.toDouble() ?? 0.5;
      final reasoning = json['reasoning'] as String? ?? '';
      final params = json['params'] as Map<String, dynamic>? ?? {};

      return IntentResult(
        intent: _mapIntent(intentStr),
        confidence: confidence,
        reasoning: reasoning,
        params: params,
      );
    } catch (_) {
      return IntentResult(
        intent: UserIntent.normalChat,
        confidence: 0.5,
        reasoning: 'Failed to parse intent, defaulting to normal chat',
      );
    }
  }

  UserIntent _mapIntent(String intent) {
    switch (intent) {
      case 'normal_chat':
        return UserIntent.normalChat;
      case 'knowledge_query':
        return UserIntent.knowledgeQuery;
      case 'web_search':
        return UserIntent.webSearch;
      case 'file_operation':
        return UserIntent.fileOperation;
      case 'schedule_management':
        return UserIntent.scheduleManagement;
      case 'profile_update':
        return UserIntent.profileUpdate;
      case 'note_taking':
        return UserIntent.noteTaking;
      default:
        return UserIntent.normalChat;
    }
  }
}
