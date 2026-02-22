import 'base_agent.dart';
import 'intent_agent.dart';
import 'file_agent.dart';
import 'schedule_agent.dart';
import 'advanced_schedule_agent.dart';
import 'knowledge_agent.dart';
import 'notes_agent.dart';
import 'personal_info_agent.dart';
import 'web_search_agent.dart';
import 'daily_diary_agent.dart';
import '../services/llm_service.dart';
import '../providers/settings_provider.dart';

class AgentRouter {
  final ApiConfig apiConfig;
  late final LlmService _llm;
  late final IntentRecognitionAgent _intentAgent;
  late final FileOperationAgent _fileAgent;
  late final ScheduleAgent _scheduleAgent;
  late final AdvancedScheduleAgent _advancedScheduleAgent;
  late final KnowledgeBaseAgent _knowledgeAgent;
  late final NotesAgent _notesAgent;
  late final PersonalInfoAgent _personalInfoAgent;
  late final WebSearchAgent _webSearchAgent;
  late final DailyDiaryAgent _dailyDiaryAgent;

  AgentRouter({required this.apiConfig}) {
    _llm = LlmService(apiConfig);
    _intentAgent = IntentRecognitionAgent(llm: _llm);
    _fileAgent = FileOperationAgent(llm: _llm);
    _scheduleAgent = ScheduleAgent(llm: _llm);
    _advancedScheduleAgent = AdvancedScheduleAgent(llm: _llm);
    _knowledgeAgent = KnowledgeBaseAgent(llm: _llm);
    _notesAgent = NotesAgent(llm: _llm);
    _personalInfoAgent = PersonalInfoAgent(llm: _llm);
    _webSearchAgent = WebSearchAgent(llm: _llm);
    _dailyDiaryAgent = DailyDiaryAgent(llm: _llm);
  }

  /// Recognize intent without executing any agent (for pre-routing decisions)
  Future<UserIntent> recognizeIntent(AgentInput input) async {
    final intentResult = await _intentAgent.execute(input);
    final intentName =
        intentResult.metadata['intent'] as String? ?? 'normalChat';
    final confidence =
        (intentResult.metadata['confidence'] as num?)?.toDouble() ?? 0.5;
    final intent = _mapStringToIntent(intentName);
    if (confidence < 0.6 && intent != UserIntent.normalChat) {
      return UserIntent.normalChat;
    }
    return intent;
  }

  /// Process a user message through intent recognition and route to the appropriate agent
  Future<AgentResult> process(AgentInput input) async {
    // Pre-check: PDF attachments always route to AdvancedScheduleAgent
    final hasPdf = input.attachments
        .any((a) => a.toLowerCase().endsWith('.pdf'));
    if (hasPdf) {
      return _advancedScheduleAgent.execute(input);
    }

    // Step 1: Recognize intent
    final intentResult = await _intentAgent.execute(input);
    final intentName =
        intentResult.metadata['intent'] as String? ?? 'normalChat';
    final confidence =
        (intentResult.metadata['confidence'] as num?)?.toDouble() ?? 0.5;
    final intent = _mapStringToIntent(intentName);

    // Step 2: Low confidence → fallback to normal chat
    if (confidence < 0.6 && intent != UserIntent.normalChat) {
      return _handleNormalChat(input);
    }

    // Step 3: Route to the appropriate agent
    switch (intent) {
      case UserIntent.fileOperation:
        return _fileAgent.execute(input);

      case UserIntent.scheduleManagement:
        return _scheduleAgent.execute(input);

      case UserIntent.knowledgeQuery:
        return _knowledgeAgent.execute(input);

      case UserIntent.noteTaking:
        return _notesAgent.execute(input);

      case UserIntent.profileUpdate:
        return _personalInfoAgent.execute(input);

      case UserIntent.webSearch:
        return _webSearchAgent.execute(input);

      case UserIntent.dailyDiary:
        // Pass intent params via extraContext for weekly summary detection
        final diaryInput = AgentInput(
          userMessage: input.userMessage,
          attachments: input.attachments,
          chatHistory: input.chatHistory,
          storagePath: input.storagePath,
          extraContext: {
            ...input.extraContext,
            'params': intentResult.metadata['params'] ?? {},
          },
        );
        return _dailyDiaryAgent.execute(diaryInput);

      case UserIntent.normalChat:
      case UserIntent.unknown:
        return _handleNormalChat(input);
    }
  }

  Future<AgentResult> _handleNormalChat(AgentInput input) async {
    try {
      final messages = <Map<String, String>>[];
      for (final msg in input.chatHistory) {
        messages.add(msg);
      }
      messages.add({'role': 'user', 'content': input.userMessage});

      final response = await _llm.chat(
        messages,
        systemPrompt:
            'You are Digital Ego, a personal AI assistant. Be helpful, concise, and friendly. '
            'Respond in the same language the user uses.',
      );

      return AgentResult(message: response);
    } catch (e) {
      return AgentResult(message: 'Error: $e');
    }
  }

  UserIntent _mapStringToIntent(String name) {
    switch (name) {
      case 'normalChat':
        return UserIntent.normalChat;
      case 'knowledgeQuery':
        return UserIntent.knowledgeQuery;
      case 'webSearch':
        return UserIntent.webSearch;
      case 'fileOperation':
        return UserIntent.fileOperation;
      case 'scheduleManagement':
        return UserIntent.scheduleManagement;
      case 'profileUpdate':
        return UserIntent.profileUpdate;
      case 'noteTaking':
        return UserIntent.noteTaking;
      case 'dailyDiary':
        return UserIntent.dailyDiary;
      default:
        return UserIntent.normalChat;
    }
  }
}
