/// Base class for all agents
abstract class BaseAgent {
  final String name;
  final String description;

  BaseAgent({required this.name, required this.description});

  /// Execute the agent with the given input and return a response
  Future<AgentResult> execute(AgentInput input);
}

class AgentInput {
  final String userMessage;
  final List<String> attachments;
  final List<Map<String, String>> chatHistory;
  final String storagePath;
  final Map<String, dynamic> extraContext;

  AgentInput({
    required this.userMessage,
    this.attachments = const [],
    this.chatHistory = const [],
    required this.storagePath,
    this.extraContext = const {},
  });
}

class AgentResult {
  final String message;
  final AgentAction? action;
  final Map<String, dynamic> metadata;

  AgentResult({
    required this.message,
    this.action,
    this.metadata = const {},
  });
}

enum AgentActionType {
  none,
  fileCreate,
  fileEdit,
  fileDelete,
  fileMove,
  fileSave,
  scheduleAdd,
  scheduleUpdate,
  scheduleDelete,
  profileUpdate,
  noteCreate,
  noteUpdate,
  diaryUpdate,
}

class AgentAction {
  final AgentActionType type;
  final String? filePath;
  final String? content;
  final Map<String, dynamic> params;

  AgentAction({
    required this.type,
    this.filePath,
    this.content,
    this.params = const {},
  });
}

/// Recognized user intent
enum UserIntent {
  normalChat,
  knowledgeQuery,
  webSearch,
  fileOperation,
  scheduleManagement,
  profileUpdate,
  noteTaking,
  dailyDiary,
  unknown,
}

class IntentResult {
  final UserIntent intent;
  final double confidence;
  final String reasoning;
  final Map<String, dynamic> params;

  IntentResult({
    required this.intent,
    this.confidence = 1.0,
    this.reasoning = '',
    this.params = const {},
  });
}
