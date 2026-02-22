import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import 'package:path/path.dart' as p;
import 'settings_provider.dart';
import 'schedule_provider.dart';
import '../agents/agent_router.dart';
import '../agents/base_agent.dart';
import '../agents/personal_info_agent.dart';
import '../services/llm_service.dart';

class ChatMessage {
  final String id;
  final String role; // 'user' or 'assistant'
  final String content;
  final DateTime timestamp;
  final List<String> attachments; // file paths

  ChatMessage({
    required this.id,
    required this.role,
    required this.content,
    required this.timestamp,
    this.attachments = const [],
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'role': role,
        'content': content,
        'timestamp': timestamp.toIso8601String(),
        'attachments': attachments,
      };

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
        id: json['id'] as String,
        role: json['role'] as String,
        content: json['content'] as String,
        timestamp: DateTime.parse(json['timestamp'] as String),
        attachments: (json['attachments'] as List<dynamic>?)
                ?.map((e) => e as String)
                .toList() ??
            [],
      );
}

class ChatSession {
  final String id;
  String name;
  final DateTime createdAt;
  DateTime updatedAt;

  ChatSession({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.updatedAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory ChatSession.fromJson(Map<String, dynamic> json) => ChatSession(
        id: json['id'] as String,
        name: json['name'] as String,
        createdAt: DateTime.parse(json['createdAt'] as String),
        updatedAt: DateTime.parse(json['updatedAt'] as String),
      );
}

class ChatProvider extends ChangeNotifier {
  List<ChatSession> _sessions = [];
  ChatSession? _currentSession;
  List<ChatMessage> _messages = [];
  bool _isLoading = false;
  String _storagePath = '';
  ScheduleProvider? _scheduleProvider;
  AgentRouter? _agentRouter;
  ApiConfig? _lastApiConfig;

  List<ChatSession> get sessions => List.unmodifiable(_sessions);
  ChatSession? get currentSession => _currentSession;
  List<ChatMessage> get messages => List.unmodifiable(_messages);
  bool get isLoading => _isLoading;

  /// Cancel the current loading operation
  void cancelLoading() {
    if (_isLoading) {
      _isLoading = false;
      _addAssistantMessage('(Request cancelled)');
      notifyListeners();
    }
  }

  /// Remove the last assistant message (used for retry)
  void removeLastAssistantMessage() {
    for (int i = _messages.length - 1; i >= 0; i--) {
      if (_messages[i].role == 'assistant') {
        _messages.removeAt(i);
        notifyListeners();
        return;
      }
    }
  }

  /// Resend an existing user message (for retry after error)
  Future<void> resendMessage(
    ChatMessage userMessage, {
    ApiConfig? apiConfig,
  }) async {
    if (_storagePath.isEmpty || _currentSession == null) return;

    _isLoading = true;
    notifyListeners();

    try {
      if (apiConfig == null) {
        _addAssistantMessage(
            'Please configure an API provider in Settings first.');
      } else {
        if (_agentRouter == null || _lastApiConfig != apiConfig) {
          _agentRouter = AgentRouter(apiConfig: apiConfig);
          _lastApiConfig = apiConfig;
        }
        final router = _agentRouter!;

        final history = getContextMessages()
            .where((m) => m != userMessage)
            .map((m) => {'role': m.role, 'content': m.content})
            .toList();

        final input = AgentInput(
          userMessage: userMessage.content,
          attachments: userMessage.attachments,
          chatHistory: history,
          storagePath: _storagePath,
        );

        final imagePaths = _getImagePaths(userMessage.attachments);
        if (imagePaths.isNotEmpty) {
          final llm = LlmService(apiConfig);
          final multiMessages = <MultiModalMessage>[];
          for (final msg in history) {
            multiMessages.add(
              MultiModalMessage.text(msg['role']!, msg['content']!),
            );
          }
          final parts = <ContentPart>[ContentPart.text(userMessage.content)];
          for (final imgPath in imagePaths) {
            parts.add(ContentPart.image(imgPath));
          }
          multiMessages.add(MultiModalMessage(role: 'user', parts: parts));
          final response = await llm.chatMultiModal(
            multiMessages,
            systemPrompt:
                'You are Digital Ego, a personal AI assistant. Be helpful, concise, and friendly. '
                'Respond in the same language the user uses. '
                'When the user shares images, describe what you see and respond accordingly.',
          );
          _addAssistantMessage(response);
        } else {
          final result = await router.process(input);
          _addAssistantMessage(result.message);

          if (result.action != null &&
              (result.action!.type == AgentActionType.scheduleAdd ||
               result.action!.type == AgentActionType.scheduleUpdate ||
               result.action!.type == AgentActionType.scheduleDelete)) {
            _scheduleProvider?.refreshCurrentSchedule();
          }
        }
      }
    } catch (e) {
      _addAssistantMessage('Error: $e');
    }

    _isLoading = false;
    _currentSession!.updatedAt = DateTime.now();
    await _saveMessages();
    await File(_sessionMetaFile(_currentSession!.id))
        .writeAsString(jsonEncode(_currentSession!.toJson()));
    notifyListeners();
  }

  String get _chatHistoryPath => p.join(_storagePath, 'chat_history');

  void setScheduleProvider(ScheduleProvider provider) {
    _scheduleProvider = provider;
  }

  Future<void> init(String storagePath) async {
    _storagePath = storagePath;
    await _ensureDirectories();
    await _loadSessions();
    if (_sessions.isNotEmpty) {
      await switchSession(_sessions.first.id);
    }
    notifyListeners();
  }

  Future<void> _ensureDirectories() async {
    final dir = Directory(_chatHistoryPath);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
  }

  String _sessionDir(String sessionId) =>
      p.join(_chatHistoryPath, sessionId);

  String _sessionMetaFile(String sessionId) =>
      p.join(_sessionDir(sessionId), 'meta.json');

  String _messagesFile(String sessionId) =>
      p.join(_sessionDir(sessionId), 'messages.json');

  String _sessionFilesDir(String sessionId) =>
      p.join(_sessionDir(sessionId), 'files');

  Future<void> _loadSessions() async {
    final dir = Directory(_chatHistoryPath);
    if (!await dir.exists()) return;

    _sessions = [];
    await for (final entity in dir.list()) {
      if (entity is Directory) {
        final metaFile = File(_sessionMetaFile(p.basename(entity.path)));
        if (await metaFile.exists()) {
          final json = jsonDecode(await metaFile.readAsString());
          _sessions.add(ChatSession.fromJson(json));
        }
      }
    }
    _sessions.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  Future<void> createSession({String? name}) async {
    if (_storagePath.isEmpty) return;
    final id = const Uuid().v4();
    final now = DateTime.now();
    final session = ChatSession(
      id: id,
      name: name ?? 'New Chat',
      createdAt: now,
      updatedAt: now,
    );

    final sessionDir = Directory(_sessionDir(id));
    await sessionDir.create(recursive: true);
    await File(_sessionMetaFile(id)).writeAsString(jsonEncode(session.toJson()));
    await File(_messagesFile(id)).writeAsString(jsonEncode([]));

    _sessions.insert(0, session);
    await switchSession(id);
  }

  Future<void> switchSession(String sessionId) async {
    _currentSession = _sessions.firstWhere((s) => s.id == sessionId);
    await _loadMessages(sessionId);
    notifyListeners();
  }

  Future<void> _loadMessages(String sessionId) async {
    final file = File(_messagesFile(sessionId));
    if (await file.exists()) {
      final List<dynamic> list = jsonDecode(await file.readAsString());
      // Guard: only update if this session is still the current one
      if (_currentSession?.id != sessionId) return;
      _messages = list.map((e) => ChatMessage.fromJson(e)).toList();
    } else {
      if (_currentSession?.id != sessionId) return;
      _messages = [];
    }
  }

  Future<void> _saveMessages() async {
    if (_currentSession == null) return;
    final file = File(_messagesFile(_currentSession!.id));
    await file.writeAsString(
      jsonEncode(_messages.map((m) => m.toJson()).toList()),
    );
  }

  Future<void> renameSession(String sessionId, String newName) async {
    final session = _sessions.firstWhere((s) => s.id == sessionId);
    session.name = newName;
    session.updatedAt = DateTime.now();
    await File(_sessionMetaFile(sessionId))
        .writeAsString(jsonEncode(session.toJson()));
    notifyListeners();
  }

  Future<void> deleteSession(String sessionId) async {
    final dir = Directory(_sessionDir(sessionId));
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
    _sessions.removeWhere((s) => s.id == sessionId);
    if (_currentSession?.id == sessionId) {
      if (_sessions.isNotEmpty) {
        await switchSession(_sessions.first.id);
      } else {
        _currentSession = null;
        _messages = [];
      }
    }
    notifyListeners();
  }

  /// Copy uploaded files to the session directory and return new paths
  Future<List<String>> _saveAttachmentsToSession(
    List<String> attachments,
  ) async {
    if (_currentSession == null || attachments.isEmpty) return attachments;

    final filesDir = Directory(_sessionFilesDir(_currentSession!.id));
    if (!await filesDir.exists()) {
      await filesDir.create(recursive: true);
    }

    final savedPaths = <String>[];
    for (final srcPath in attachments) {
      final srcFile = File(srcPath);
      if (!await srcFile.exists()) {
        savedPaths.add(srcPath);
        continue;
      }

      // If file is already in the session dir, skip copying
      if (srcPath.startsWith(filesDir.path)) {
        savedPaths.add(srcPath);
        continue;
      }

      final fileName = p.basename(srcPath);
      final destPath = p.join(filesDir.path, fileName);
      final destFile = File(destPath);

      // Avoid overwriting: add timestamp if file exists
      String finalPath = destPath;
      if (await destFile.exists()) {
        final nameNoExt = p.basenameWithoutExtension(fileName);
        final ext = p.extension(fileName);
        final ts = DateTime.now().millisecondsSinceEpoch;
        finalPath = p.join(filesDir.path, '${nameNoExt}_$ts$ext');
      }

      await srcFile.copy(finalPath);
      savedPaths.add(finalPath);
    }

    return savedPaths;
  }

  /// Get image paths from attachments
  static List<String> _getImagePaths(List<String> attachments) {
    const imageExtensions = ['.jpg', '.jpeg', '.png', '.gif', '.webp'];
    return attachments
        .where(
          (path) => imageExtensions.contains(p.extension(path).toLowerCase()),
        )
        .toList();
  }

  /// Get non-image file paths from attachments
  static List<String> _getNonImagePaths(List<String> attachments) {
    const imageExtensions = ['.jpg', '.jpeg', '.png', '.gif', '.webp'];
    return attachments
        .where(
          (path) => !imageExtensions.contains(p.extension(path).toLowerCase()),
        )
        .toList();
  }

  Future<void> sendMessage(
    String content, {
    List<String> attachments = const [],
    ApiConfig? apiConfig,
  }) async {
    if (_storagePath.isEmpty) return;
    if (_currentSession == null) {
      await createSession();
    }

    // Save attachments to session directory
    final savedAttachments = await _saveAttachmentsToSession(attachments);

    final userMessage = ChatMessage(
      id: const Uuid().v4(),
      role: 'user',
      content: content,
      timestamp: DateTime.now(),
      attachments: savedAttachments,
    );
    _messages.add(userMessage);
    notifyListeners();

    // Auto-rename session if it's the first message
    if (_messages.where((m) => m.role == 'user').length == 1) {
      final name = content.length > 30
          ? '${content.substring(0, 30)}...'
          : content;
      await renameSession(_currentSession!.id, name);
    }

    _isLoading = true;
    notifyListeners();

    try {
      if (apiConfig == null) {
        _addAssistantMessage(
            'Please configure an API provider in Settings first.');
      } else {
        // Use persistent AgentRouter (recreate only when config changes)
        if (_agentRouter == null || _lastApiConfig != apiConfig) {
          _agentRouter = AgentRouter(apiConfig: apiConfig);
          _lastApiConfig = apiConfig;
        }
        final router = _agentRouter!;

        // Build conversation history for context
        final history = getContextMessages()
            .where((m) => m != userMessage)
            .map((m) => {'role': m.role, 'content': m.content})
            .toList();

        // Build file context for non-image attachments
        String messageWithContext = content;
        final nonImageFiles = _getNonImagePaths(savedAttachments);
        if (nonImageFiles.isNotEmpty) {
          final fileContext = StringBuffer();
          fileContext.writeln('\n\n[Attached files:]');
          for (final filePath in nonImageFiles) {
            final file = File(filePath);
            final fileName = p.basename(filePath);
            final ext = p.extension(filePath).toLowerCase();
            if (['.md', '.txt', '.json', '.csv', '.log'].contains(ext) &&
                await file.exists()) {
              final fileContent = await file.readAsString();
              final truncated = fileContent.length > 3000
                  ? '${fileContent.substring(0, 3000)}...(truncated)'
                  : fileContent;
              fileContext.writeln('--- $fileName ---');
              fileContext.writeln(truncated);
            } else {
              fileContext.writeln('- $fileName (binary file)');
            }
          }
          messageWithContext = '$content${fileContext.toString()}';
        }

        final input = AgentInput(
          userMessage: messageWithContext,
          attachments: savedAttachments,
          chatHistory: history,
          storagePath: _storagePath,
        );

        // Check if we have images and should use multi-modal
        final imagePaths = _getImagePaths(savedAttachments);
        if (imagePaths.isNotEmpty) {
          // Use multi-modal chat directly for messages with images
          final llm = LlmService(apiConfig);
          final multiMessages = <MultiModalMessage>[];

          // Add history as text-only messages
          for (final msg in history) {
            multiMessages.add(
              MultiModalMessage.text(msg['role']!, msg['content']!),
            );
          }

          // Build current message with images
          final parts = <ContentPart>[ContentPart.text(messageWithContext)];
          for (final imgPath in imagePaths) {
            parts.add(ContentPart.image(imgPath));
          }
          multiMessages.add(MultiModalMessage(role: 'user', parts: parts));

          final response = await llm.chatMultiModal(
            multiMessages,
            systemPrompt:
                'You are Digital Ego, a personal AI assistant. Be helpful, concise, and friendly. '
                'Respond in the same language the user uses. '
                'When the user shares images, describe what you see and respond accordingly.',
          );
          _addAssistantMessage(response);
        } else {
          // Text-only: use agent router
          final result = await router.process(input);
          _addAssistantMessage(result.message);

          // If the agent modified schedule files, refresh ScheduleProvider
          if (result.action != null &&
              (result.action!.type == AgentActionType.scheduleAdd ||
               result.action!.type == AgentActionType.scheduleUpdate ||
               result.action!.type == AgentActionType.scheduleDelete)) {
            _scheduleProvider?.refreshCurrentSchedule();
          }
        }

        // Background: run personal info agent to extract profile info
        _runPersonalInfoAgent(apiConfig, history, content);
      }
    } catch (e) {
      _addAssistantMessage('Error: $e');
    }

    _isLoading = false;
    _currentSession!.updatedAt = DateTime.now();
    await _saveMessages();
    await File(_sessionMetaFile(_currentSession!.id))
        .writeAsString(jsonEncode(_currentSession!.toJson()));
    notifyListeners();
  }

  /// Run personal info agent in the background (fire-and-forget)
  void _runPersonalInfoAgent(
    ApiConfig apiConfig,
    List<Map<String, String>> history,
    String lastMessage,
  ) {
    // Only run every few messages to avoid excessive API calls
    final userMsgCount = _messages.where((m) => m.role == 'user').length;
    if (userMsgCount % 3 != 0) return;

    Future(() async {
      try {
        final llm = LlmService(apiConfig);
        final agent = PersonalInfoAgent(llm: llm);
        await agent.analyzeConversation(
          [...history, {'role': 'user', 'content': lastMessage}],
          _storagePath,
        );
      } catch (e) {
        debugPrint('PersonalInfoAgent error: $e');
      }
    });
  }

  void _addAssistantMessage(String content) {
    _messages.add(ChatMessage(
      id: const Uuid().v4(),
      role: 'assistant',
      content: content,
      timestamp: DateTime.now(),
    ));
  }

  /// Get recent messages for context (last N messages)
  List<ChatMessage> getContextMessages({int maxMessages = 20}) {
    if (_messages.length <= maxMessages) return _messages;
    return _messages.sublist(_messages.length - maxMessages);
  }
}
