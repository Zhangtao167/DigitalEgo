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
import '../agents/daily_diary_agent.dart';
import '../services/llm_service.dart';
import '../services/pdf_generator.dart';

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
  final String mode; // 'daily' or 'recording'
  final String? tripName; // name for recording sessions

  ChatSession({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.updatedAt,
    this.mode = 'daily',
    this.tripName,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'mode': mode,
        if (tripName != null) 'tripName': tripName,
      };

  factory ChatSession.fromJson(Map<String, dynamic> json) => ChatSession(
        id: json['id'] as String,
        name: json['name'] as String,
        createdAt: DateTime.parse(json['createdAt'] as String),
        updatedAt: DateTime.parse(json['updatedAt'] as String),
        mode: json['mode'] as String? ?? 'daily',
        tripName: json['tripName'] as String?,
      );

  bool get isRecording => mode == 'recording';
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
        if (imagePaths.isNotEmpty && _supportsMultiModal(apiConfig)) {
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
            systemPrompt: _multiModalSystemPrompt,
          );

          final diaryMatch =
              RegExp(r'\[DIARY_ENTRY\](.*?)\[/DIARY_ENTRY\]', dotAll: true)
                  .firstMatch(response);
          final cleanResponse = response
              .replaceAll(
                  RegExp(r'\[DIARY_ENTRY\].*?\[/DIARY_ENTRY\]', dotAll: true),
                  '')
              .trim();
          _addAssistantMessage(cleanResponse);

          if (diaryMatch != null) {
            _processDiaryEntry(
              diaryData: diaryMatch.group(1)!.trim(),
              imagePaths: imagePaths,
              userMessage: userMessage.content,
            );
          }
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
    await _ensureProfileTemplates();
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

  Future<void> _ensureProfileTemplates() async {
    if (_storagePath.isEmpty) return;
    await PersonalInfoAgent.ensureProfileTemplates(_storagePath);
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

  /// Create a recording session for trip logging
  Future<void> createRecordingSession(String tripName) async {
    if (_storagePath.isEmpty) return;
    final id = const Uuid().v4();
    final now = DateTime.now();
    final session = ChatSession(
      id: id,
      name: tripName,
      createdAt: now,
      updatedAt: now,
      mode: 'recording',
      tripName: tripName,
    );

    final sessionDir = Directory(_sessionDir(id));
    await sessionDir.create(recursive: true);
    await File(_sessionMetaFile(id)).writeAsString(jsonEncode(session.toJson()));
    await File(_messagesFile(id)).writeAsString(jsonEncode([]));

    // Create recording subdirectories
    final recordDir = p.join(_storagePath, 'recordings', tripName);
    await Directory(p.join(recordDir, 'photos')).create(recursive: true);
    await Directory(p.join(recordDir, 'audio')).create(recursive: true);
    await Directory(p.join(recordDir, 'files')).create(recursive: true);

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

      // If recording mode, also copy to recordings directory
      if (_currentSession!.isRecording && _currentSession!.tripName != null) {
        final recordBase =
            p.join(_storagePath, 'recordings', _currentSession!.tripName!);
        final ext = p.extension(finalPath).toLowerCase();
        String subDir;
        if (['.jpg', '.jpeg', '.png', '.gif', '.webp'].contains(ext)) {
          subDir = 'photos';
        } else if (['.m4a', '.mp3', '.wav', '.aac'].contains(ext)) {
          subDir = 'audio';
        } else {
          subDir = 'files';
        }
        final recordDir = Directory(p.join(recordBase, subDir));
        if (await recordDir.exists()) {
          await File(finalPath).copy(
            p.join(recordDir.path, p.basename(finalPath)),
          );
        }
      }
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

  /// Check if the API provider supports multi-modal (vision) input.
  /// Delegates to LlmService which knows each provider's vision capabilities.
  static bool _supportsMultiModal(ApiConfig config) {
    return LlmService.supportsMultiModal(config);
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
        // Check for travel diary PDF generation request (recording mode only)
        if (_currentSession!.isRecording &&
            TravelDiaryPdfGenerator.isTravelDiaryRequest(content)) {
          try {
            final pdfPath = await TravelDiaryPdfGenerator.generate(
              tripName: _currentSession!.tripName ?? _currentSession!.name,
              messages: _messages,
              storagePath: _storagePath,
            );
            final relativePath = pdfPath.startsWith(_storagePath)
                ? '~${pdfPath.substring(_storagePath.length)}'
                : pdfPath;
            _addAssistantMessage(
              'Travel diary PDF generated!\n\n`$relativePath`',
            );
          } catch (e) {
            _addAssistantMessage('Failed to generate PDF: $e');
          }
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
        if (imagePaths.isNotEmpty && _supportsMultiModal(apiConfig)) {
          // Images ALWAYS go through multi-modal vision directly
          // (no pre-intent recognition — the vision model sees the image and
          // handles diary/schedule/file-save detection via structured tags)
          final llm = LlmService(apiConfig);
          final multiMessages = <MultiModalMessage>[];

          for (final msg in history) {
            multiMessages.add(
              MultiModalMessage.text(msg['role']!, msg['content']!),
            );
          }

          final parts = <ContentPart>[ContentPart.text(messageWithContext)];
          for (final imgPath in imagePaths) {
            parts.add(ContentPart.image(imgPath));
          }
          multiMessages.add(MultiModalMessage(role: 'user', parts: parts));

          final response = await llm.chatMultiModal(
            multiMessages,
            systemPrompt: _multiModalSystemPrompt,
          );

          // Post-process structured action tags from vision response
          await _processMultiModalResponse(
            response: response,
            imagePaths: imagePaths,
            userMessage: content,
            router: router,
            input: input,
            apiConfig: apiConfig,
          );
        } else if (imagePaths.isNotEmpty) {
          // Images present but provider doesn't support vision
          final visionInfo = LlmService.getVisionModel(apiConfig) == null
              ? '\n\n(Note: ${apiConfig.providerName} does not support image analysis. '
                'Images were saved but not analyzed. Use Google, OpenAI, Anthropic, or Moonshot for image analysis.)'
              : '';
          final result = await router.process(input);
          _addAssistantMessage('${result.message}$visionInfo');

          if (result.action != null &&
              (result.action!.type == AgentActionType.scheduleAdd ||
               result.action!.type == AgentActionType.scheduleUpdate ||
               result.action!.type == AgentActionType.scheduleDelete)) {
            _scheduleProvider?.refreshCurrentSchedule();
          }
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
        } // end of normal agent processing else block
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

  /// Enhanced system prompt for multi-modal chat with action detection
  static const _multiModalSystemPrompt =
      'You are Digital Ego, a personal AI assistant. Be helpful, concise, and friendly. '
      'Respond in the same language the user uses. '
      'When the user shares images, describe what you see and respond accordingly.\n\n'
      '## Action Detection\n'
      'After your natural response, if any of the following conditions apply, '
      'append the corresponding action tag at the END of your response:\n\n'
      '### 1. Daily Diary Recording\n'
      'If the image shows food/meals, exercise, daily life activities, '
      'AND the user is logging/recording/modifying (e.g., 记录, 修改, 更新, 早餐, 午餐, 晚餐, 运动, 日记, breakfast, lunch, dinner, workout):\n'
      '[DIARY_ENTRY]\n'
      'action: add|modify\n'
      'category: diet|exercise|sleep|activity|thought\n'
      'meal_type: breakfast|lunch|dinner|snack|none\n'
      'description: <brief description of the NEW content>\n'
      '[/DIARY_ENTRY]\n\n'
      '### 2. Schedule/Event in Image\n'
      'If the image contains a schedule, timetable, calendar, event list, or conference program, '
      'AND the user asks to add/record/save these events (e.g., 添加日程, 加到日历, 帮我记一下, add to schedule):\n'
      '[SCHEDULE_DATA]\n'
      '<extract each event as: date|time|title|location, one per line>\n'
      '[/SCHEDULE_DATA]\n\n'
      '### 3. File Save Request\n'
      'If the user explicitly asks to save/store the image (e.g., 保存, 存一下, save this):\n'
      '[FILE_SAVE]\n'
      'filename: <suggested filename>\n'
      'category: <photo|document|screenshot|other>\n'
      '[/FILE_SAVE]\n\n'
      'Rules:\n'
      '- Only add action tags when the intent is CLEAR from both the image and user message\n'
      '- Do NOT add tags for general questions like "what is this?" or "describe this"\n'
      '- You may add MULTIPLE tags if appropriate\n'
      '- Always give a natural response BEFORE any tags';

  /// Process multi-modal vision response: extract action tags, perform operations,
  /// then show clean message with file paths.
  Future<void> _processMultiModalResponse({
    required String response,
    required List<String> imagePaths,
    required String userMessage,
    required AgentRouter router,
    required AgentInput input,
    required ApiConfig apiConfig,
  }) async {
    // Extract all action tags
    final diaryMatch =
        RegExp(r'\[DIARY_ENTRY\](.*?)\[/DIARY_ENTRY\]', dotAll: true)
            .firstMatch(response);
    final scheduleMatch =
        RegExp(r'\[SCHEDULE_DATA\](.*?)\[/SCHEDULE_DATA\]', dotAll: true)
            .firstMatch(response);
    final fileSaveMatch =
        RegExp(r'\[FILE_SAVE\](.*?)\[/FILE_SAVE\]', dotAll: true)
            .firstMatch(response);

    // Remove all action tags from user-visible response
    String cleanResponse = response
        .replaceAll(
            RegExp(r'\[DIARY_ENTRY\].*?\[/DIARY_ENTRY\]', dotAll: true), '')
        .replaceAll(
            RegExp(r'\[SCHEDULE_DATA\].*?\[/SCHEDULE_DATA\]', dotAll: true), '')
        .replaceAll(
            RegExp(r'\[FILE_SAVE\].*?\[/FILE_SAVE\]', dotAll: true), '')
        .trim();

    // Process operations BEFORE showing the message (so file exists when user clicks link)
    final actions = <String>[];
    final today = DateTime.now().toIso8601String().substring(0, 10);

    if (diaryMatch != null) {
      try {
        await _processDiaryEntrySync(
          diaryData: diaryMatch.group(1)!.trim(),
          imagePaths: imagePaths,
          userMessage: userMessage,
          apiConfig: apiConfig,
          chatHistory: input.chatHistory,
        );
        actions.add('diary updated');
        cleanResponse += '\n\n`~/daily/$today/diary.md`';
      } catch (e) {
        debugPrint('Diary processing error: $e');
        actions.add('diary update failed');
      }
    }

    if (scheduleMatch != null) {
      _processScheduleFromImage(
        scheduleData: scheduleMatch.group(1)!.trim(),
        router: router,
        input: input,
      );
      actions.add('schedule items extracted');
      cleanResponse += '\n\n`~/schedules/`';
    }

    if (fileSaveMatch != null) {
      _processFileSave(
        fileSaveData: fileSaveMatch.group(1)!.trim(),
        imagePaths: imagePaths,
      );
      String saveCategory = 'photo';
      for (final line in fileSaveMatch.group(1)!.split('\n')) {
        if (line.trim().startsWith('category:')) {
          saveCategory = line.trim().substring(9).trim();
        }
      }
      actions.add('image saved');
      cleanResponse += '\n\n`~/files/$saveCategory/`';
    }

    if (actions.isNotEmpty) {
      cleanResponse += '\n\n_(${actions.join(', ')})_';
    }

    _addAssistantMessage(cleanResponse);
  }

  /// Process schedule data extracted from an image (async)
  void _processScheduleFromImage({
    required String scheduleData,
    required AgentRouter router,
    required AgentInput input,
  }) {
    if (_storagePath.isEmpty) return;

    Future(() async {
      try {
        // Parse schedule lines: date|time|title|location
        final lines = scheduleData.split('\n').where((l) => l.trim().isNotEmpty);
        final scheduleDir = p.join(_storagePath, 'schedules');
        await Directory(scheduleDir).create(recursive: true);

        final addedDates = <String>{};
        for (final line in lines) {
          final parts = line.split('|').map((s) => s.trim()).toList();
          if (parts.length >= 3) {
            final date = parts[0]; // YYYY-MM-DD
            final time = parts[1]; // HH:MM or time range
            final title = parts[2];
            final location = parts.length > 3 ? parts[3] : '';

            if (date.isEmpty || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date)) {
              continue;
            }

            final scheduleFile = File(p.join(scheduleDir, '$date.md'));
            String content = '';
            if (await scheduleFile.exists()) {
              content = await scheduleFile.readAsString();
            } else {
              content = '# $date Schedule\n\n';
            }

            final entry = location.isNotEmpty
                ? '- [ ] $time $title @$location'
                : '- [ ] $time $title';
            content += '$entry\n';
            await scheduleFile.writeAsString(content);
            addedDates.add(date);
          }
        }

        if (addedDates.isNotEmpty) {
          _scheduleProvider?.refreshCurrentSchedule();
        }
      } catch (e) {
        // Silent fail for async post-processing
      }
    });
  }

  /// Process file save request from image (async)
  void _processFileSave({
    required String fileSaveData,
    required List<String> imagePaths,
  }) {
    if (_storagePath.isEmpty || imagePaths.isEmpty) return;

    Future(() async {
      try {
        // Parse save data
        String filename = '';
        String category = 'photo';
        for (final line in fileSaveData.split('\n')) {
          final trimmed = line.trim();
          if (trimmed.startsWith('filename:')) {
            filename = trimmed.substring(9).trim();
          } else if (trimmed.startsWith('category:')) {
            category = trimmed.substring(9).trim();
          }
        }

        final saveDir = p.join(_storagePath, 'files', category);
        await Directory(saveDir).create(recursive: true);

        for (int i = 0; i < imagePaths.length; i++) {
          final src = File(imagePaths[i]);
          if (!await src.exists()) continue;

          final ext = p.extension(imagePaths[i]);
          String destName;
          if (filename.isNotEmpty && imagePaths.length == 1) {
            destName = filename.contains('.') ? filename : '$filename$ext';
          } else {
            final ts = DateTime.now().millisecondsSinceEpoch;
            destName = '${category}_${ts}_$i$ext';
          }

          await src.copy(p.join(saveDir, destName));
        }
      } catch (e) {
        // Silent fail for async post-processing
      }
    });
  }

  /// Process diary entry synchronously (awaited by caller)
  /// Uses LLM to intelligently merge diary data (supports modify/add)
  Future<void> _processDiaryEntrySync({
    required String diaryData,
    required List<String> imagePaths,
    required String userMessage,
    required ApiConfig apiConfig,
    required List<Map<String, String>> chatHistory,
  }) async {
    final today =
        DateTime.now().toIso8601String().substring(0, 10); // YYYY-MM-DD
    final dailyDir = p.join(_storagePath, 'daily', today);
    await Directory(dailyDir).create(recursive: true);

    // Copy images to daily directory
    final copiedNames = <String>[];
    for (int i = 0; i < imagePaths.length; i++) {
      final src = File(imagePaths[i]);
      if (!await src.exists()) continue;
      final ext = p.extension(imagePaths[i]).toLowerCase();
      final ts = DateTime.now().millisecondsSinceEpoch;
      final destName = 'photo_${ts}_${i + 1}$ext';
      await src.copy(p.join(dailyDir, destName));
      copiedNames.add(destName);
    }

    // Load or create diary.md
    final diaryPath = p.join(dailyDir, 'diary.md');
    final diaryAgent = DailyDiaryAgent.createForPostProcess();
    final existingDiary =
        await diaryAgent.loadOrCreateDiary(diaryPath, today);

    // Build a combined description: structured data + image file refs
    final imageRef = copiedNames.isNotEmpty
        ? copiedNames.map((n) => '![photo]($n)').join(' ')
        : '';
    final mergeInput = '$diaryData${imageRef.isNotEmpty ? '\nphoto: $imageRef' : ''}';

    // Use LLM to intelligently merge (handles both add and modify)
    final llm = LlmService(apiConfig);
    final timeStr = DateTime.now().toIso8601String().substring(11, 16);

    // Include recent chat context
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
        'You are updating a daily diary markdown file. Current time: $timeStr\n\n'
        'Current diary content:\n$existingDiary\n'
        '${recentContext.isNotEmpty ? '\nRecent conversation context:\n$recentContext\n' : ''}'
        'New data from image analysis:\n$mergeInput\n\n'
        'User\'s message: $userMessage\n\n'
        'Rules:\n'
        '1. Return the COMPLETE updated diary markdown\n'
        '2. Add new information to the correct section (Diet/Exercise/Sleep/Activities/Thoughts)\n'
        '3. For diet entries, use markdown table rows: `| HH:MM | description | photo |`\n'
        '4. For non-diet entries, use bullet format: `- HH:MM - description`\n'
        '5. If the user asks to MODIFY/UPDATE/REPLACE an existing entry (修改/更新/换成/改为/替换), '
        'find the matching entry and update it IN PLACE. Do NOT add a duplicate.\n'
        '6. If adding NEW information, preserve all existing entries.\n'
        '7. Include photo references (![photo](filename)) in the appropriate column or entry.\n'
        '8. Use the same language as the user\'s message.\n\n'
        'Return ONLY the complete updated markdown content:';

    try {
      final response = await llm.chat(
        [{'role': 'user', 'content': mergePrompt}],
        temperature: 0.3,
        maxTokens: 4096,
      );

      String result = response.trim();
      if (result.isEmpty || result.length < 20) {
        // Fallback to simple insert if LLM fails
        final updated = await _updateDiaryWithData(
          existingDiary: existingDiary,
          diaryData: diaryData,
          imageFileNames: copiedNames,
          userMessage: userMessage,
        );
        if (updated != null && updated != existingDiary) {
          await File(diaryPath).writeAsString(updated);
        }
        return;
      }
      if (result.startsWith('```')) {
        result = result.replaceAll(RegExp(r'```\w*\n?'), '').trim();
      }
      await File(diaryPath).writeAsString(result);
    } catch (e) {
      // Fallback to simple insert
      debugPrint('LLM diary merge failed, using simple insert: $e');
      final updated = await _updateDiaryWithData(
        existingDiary: existingDiary,
        diaryData: diaryData,
        imageFileNames: copiedNames,
        userMessage: userMessage,
      );
      if (updated != null && updated != existingDiary) {
        await File(diaryPath).writeAsString(updated);
      }
    }

    debugPrint('Diary updated: $diaryPath (${copiedNames.length} photos)');
  }

  /// Process diary entry detected from multi-modal response (async, fire-and-forget)
  /// Used by resendMessage path
  void _processDiaryEntry({
    required String diaryData,
    required List<String> imagePaths,
    required String userMessage,
  }) {
    if (_storagePath.isEmpty) return;

    Future(() async {
      try {
        final today =
            DateTime.now().toIso8601String().substring(0, 10); // YYYY-MM-DD
        final dailyDir = p.join(_storagePath, 'daily', today);
        await Directory(dailyDir).create(recursive: true);

        // Copy images to daily directory
        final copiedNames = <String>[];
        for (int i = 0; i < imagePaths.length; i++) {
          final src = File(imagePaths[i]);
          if (!await src.exists()) continue;
          final ext = p.extension(imagePaths[i]).toLowerCase();
          final ts = DateTime.now().millisecondsSinceEpoch;
          final destName = 'photo_${ts}_${i + 1}$ext';
          await src.copy(p.join(dailyDir, destName));
          copiedNames.add(destName);
        }

        // Load or create diary.md, then update
        final diaryPath = p.join(dailyDir, 'diary.md');
        final diaryAgent = DailyDiaryAgent.createForPostProcess();
        final existingDiary =
            await diaryAgent.loadOrCreateDiary(diaryPath, today);
        final updatedDiary = await _updateDiaryWithData(
          existingDiary: existingDiary,
          diaryData: diaryData,
          imageFileNames: copiedNames,
          userMessage: userMessage,
        );
        if (updatedDiary != null && updatedDiary != existingDiary) {
          await File(diaryPath).writeAsString(updatedDiary);
        }

        debugPrint('Diary updated: $diaryPath (${copiedNames.length} photos)');
      } catch (e) {
        debugPrint('Diary post-process error: $e');
      }
    });
  }

  /// Simple diary update without LLM (uses the structured data from response)
  Future<String?> _updateDiaryWithData({
    required String existingDiary,
    required String diaryData,
    required List<String> imageFileNames,
    required String userMessage,
  }) async {
    // Parse diary data
    final lines = diaryData.split('\n');
    String category = 'activity';
    String mealType = 'none';
    String description = '';
    for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.startsWith('category:')) {
        category = trimmed.substring(9).trim();
      } else if (trimmed.startsWith('meal_type:')) {
        mealType = trimmed.substring(10).trim();
      } else if (trimmed.startsWith('description:')) {
        description = trimmed.substring(12).trim();
      }
    }

    final timeStr =
        DateTime.now().toIso8601String().substring(11, 16); // HH:MM
    final imageRef = imageFileNames.isNotEmpty
        ? imageFileNames.map((n) => '![photo]($n)').join(' ')
        : '';

    // Build the entry line — table row for diet, bullet for others
    String updated = existingDiary;
    if (category == 'diet') {
      final tableRow = '| $timeStr | $description | ${imageRef.isNotEmpty ? imageRef : ''} |';
      // Insert under the right meal subsection
      String sectionHeader;
      switch (mealType) {
        case 'breakfast':
          sectionHeader = '### Breakfast';
          break;
        case 'lunch':
          sectionHeader = '### Lunch';
          break;
        case 'dinner':
          sectionHeader = '### Dinner';
          break;
        default:
          sectionHeader = '### Snacks';
      }
      updated = _insertUnderSection(updated, sectionHeader, tableRow);
    } else {
      final entry = '- $timeStr - $description${imageRef.isNotEmpty ? ' $imageRef' : ''}';
      if (category == 'exercise') {
        updated = _insertUnderSection(updated, '## Exercise', entry);
      } else if (category == 'sleep') {
        updated = _insertUnderSection(updated, '## Sleep', entry);
      } else if (category == 'thought') {
        updated = _insertUnderSection(updated, '## Thoughts', entry);
      } else {
        updated = _insertUnderSection(updated, '## Activities', entry);
      }
    }

    return updated;
  }

  /// Insert an entry under a markdown section.
  /// For table-based sections (diet), inserts a table row after the separator.
  /// For bullet-based sections, replaces "(Not recorded)" placeholder or appends.
  String _insertUnderSection(
      String markdown, String sectionHeader, String entry) {
    final idx = markdown.indexOf(sectionHeader);
    if (idx == -1) return markdown;

    // Find the line after the section header
    final afterHeader = markdown.indexOf('\n', idx);
    if (afterHeader == -1) return '$markdown\n$entry\n';

    // Find the next section (## or ### at same or higher level)
    final headerLevel = sectionHeader.startsWith('###') ? '###' : '##';
    final nextSectionRegex = RegExp('^$headerLevel\\s', multiLine: true);
    final remaining = markdown.substring(afterHeader + 1);
    final nextMatch = nextSectionRegex.firstMatch(remaining);

    final sectionEnd =
        nextMatch != null ? afterHeader + 1 + nextMatch.start : markdown.length;
    final sectionContent = markdown.substring(afterHeader + 1, sectionEnd);

    String newSection;
    // Check if this is a table-based section (has |---|)
    if (sectionContent.contains('|---|')) {
      // Find the last table row (line starting with |) or the separator line
      final lines = sectionContent.split('\n');
      int lastTableRowIdx = -1;
      for (int i = 0; i < lines.length; i++) {
        if (lines[i].trimLeft().startsWith('|')) {
          lastTableRowIdx = i;
        }
      }
      if (lastTableRowIdx >= 0) {
        lines.insert(lastTableRowIdx + 1, entry);
        newSection = lines.join('\n');
      } else {
        newSection = '$sectionContent$entry\n';
      }
    } else if (sectionContent.contains('(Not recorded)')) {
      // Replace "(Not recorded)" placeholder
      newSection = sectionContent.replaceFirst(
          RegExp(r'-\s*\(Not recorded\)\s*\n?'), '$entry\n');
    } else {
      newSection = '${sectionContent.trimRight()}\n$entry\n';
    }

    return markdown.substring(0, afterHeader + 1) +
        newSection +
        markdown.substring(sectionEnd);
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
