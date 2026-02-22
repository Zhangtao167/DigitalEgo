import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'base_agent.dart';
import '../services/llm_service.dart';

class FileOperationAgent extends BaseAgent {
  final LlmService llm;

  FileOperationAgent({required this.llm})
      : super(
          name: 'File Operation',
          description: 'Handles file CRUD operations',
        );

  @override
  Future<AgentResult> execute(AgentInput input) async {
    final systemPrompt = '''You are a file operation assistant. The user's file storage root is: ${input.storagePath}

Analyze the user's request and determine the file operation needed.
Respond with a JSON object (no markdown code block):
{
  "action": "<create|edit|delete|move|save|list>",
  "file_path": "<full path to the file>",
  "content": "<file content if creating/editing>",
  "new_path": "<new path if moving/renaming>",
  "message": "<human-readable response to user>"
}

Rules:
- For save requests without a specific path, infer the best location based on file content
- Use markdown (.md) format for text notes
- Create subdirectories as needed (e.g., notes/, documents/, images/)
- When listing, show directory contents
- Always use full absolute paths
- File names should be descriptive and use underscores for spaces''';

    try {
      final messages = <Map<String, String>>[];

      // Include recent chat history for context
      for (final msg in input.chatHistory.reversed.take(6).toList().reversed) {
        messages.add(msg);
      }
      messages.add({'role': 'user', 'content': input.userMessage});

      final response = await llm.chat(
        messages,
        systemPrompt: systemPrompt,
        temperature: 0.2,
      );

      return await _executeFileAction(response, input);
    } catch (e) {
      return AgentResult(message: 'File operation error: $e');
    }
  }

  /// Validate that a path is within the allowed storage directory
  bool _isPathSafe(String filePath, String storagePath) {
    if (filePath.isEmpty || storagePath.isEmpty) return false;
    final canonical = p.canonicalize(filePath);
    final storageCanonical = p.canonicalize(storagePath);
    return canonical.startsWith('$storageCanonical/') ||
        canonical == storageCanonical;
  }

  Future<AgentResult> _executeFileAction(
      String response, AgentInput input) async {
    try {
      String jsonStr = response.trim();
      if (jsonStr.startsWith('```')) {
        jsonStr = jsonStr.replaceAll(RegExp(r'```\w*\n?'), '').trim();
      }

      final json =
          Map<String, dynamic>.from(_parseJson(jsonStr));
      final action = json['action'] as String? ?? '';
      final filePath = json['file_path'] as String? ?? '';
      final content = json['content'] as String? ?? '';
      final newPath = json['new_path'] as String?;
      final message = json['message'] as String? ?? 'Done.';

      // Security: validate paths are within storage directory
      if (filePath.isNotEmpty && !_isPathSafe(filePath, input.storagePath)) {
        return AgentResult(
          message: 'Security: file path must be within your storage directory.',
        );
      }
      if (newPath != null &&
          newPath.isNotEmpty &&
          !_isPathSafe(newPath, input.storagePath)) {
        return AgentResult(
          message:
              'Security: destination path must be within your storage directory.',
        );
      }

      switch (action) {
        case 'create':
        case 'save':
          if (filePath.isNotEmpty) {
            final file = File(filePath);
            await file.parent.create(recursive: true);
            await file.writeAsString(content);
            return AgentResult(
              message: '$message\n\n📄 File saved: `$filePath`',
              action: AgentAction(
                type: AgentActionType.fileCreate,
                filePath: filePath,
                content: content,
              ),
            );
          }
          break;

        case 'edit':
          if (filePath.isNotEmpty) {
            final file = File(filePath);
            if (await file.exists()) {
              await file.writeAsString(content);
              return AgentResult(
                message: '$message\n\n📝 File updated: `$filePath`',
                action: AgentAction(
                  type: AgentActionType.fileEdit,
                  filePath: filePath,
                  content: content,
                ),
              );
            } else {
              await file.parent.create(recursive: true);
              await file.writeAsString(content);
              return AgentResult(
                message: '$message\n\n📄 File created: `$filePath`',
                action: AgentAction(
                  type: AgentActionType.fileCreate,
                  filePath: filePath,
                  content: content,
                ),
              );
            }
          }
          break;

        case 'delete':
          if (filePath.isNotEmpty) {
            final isDirectory = FileSystemEntity.typeSync(filePath) ==
                    FileSystemEntityType.directory;
            final entity = isDirectory ? Directory(filePath) : File(filePath);
            if (await entity.exists()) {
              // Safety: refuse to delete directories unless user explicitly mentioned it
              if (isDirectory) {
                final msg = input.userMessage.toLowerCase();
                final explicitDir = msg.contains('folder') ||
                    msg.contains('directory') ||
                    msg.contains('文件夹') ||
                    msg.contains('目录');
                if (!explicitDir) {
                  return AgentResult(
                    message:
                        'Safety check: `$filePath` is a directory. '
                        'Please explicitly mention "folder" or "directory" to confirm deletion.',
                  );
                }
              }
              await entity.delete(recursive: isDirectory);
              return AgentResult(
                message: '$message\n\n🗑️ Deleted: `$filePath`',
                action: AgentAction(
                  type: AgentActionType.fileDelete,
                  filePath: filePath,
                ),
              );
            }
          }
          break;

        case 'move':
          if (filePath.isNotEmpty && newPath != null) {
            final entity = File(filePath);
            if (await entity.exists()) {
              await File(newPath).parent.create(recursive: true);
              await entity.rename(newPath);
              return AgentResult(
                message: '$message\n\n📦 Moved: `$filePath` → `$newPath`',
                action: AgentAction(
                  type: AgentActionType.fileMove,
                  filePath: filePath,
                  params: {'new_path': newPath},
                ),
              );
            }
          }
          break;

        case 'list':
          if (filePath.isNotEmpty) {
            final dir = Directory(filePath);
            if (await dir.exists()) {
              final entries = await dir.list().toList();
              final listing = entries.map((e) {
                final name = p.basename(e.path);
                final isDir = e is Directory;
                return '${isDir ? "📁" : "📄"} $name';
              }).join('\n');
              return AgentResult(
                message: '$message\n\n$listing',
              );
            }
          }
          break;
      }

      return AgentResult(message: message);
    } catch (e) {
      return AgentResult(message: 'Failed to execute file action: $e');
    }
  }

  dynamic _parseJson(String text) {
    // Try direct parse first
    try {
      return _decodeJson(text);
    } catch (_) {}

    // Try to find JSON in text
    final jsonMatch = RegExp(r'\{[\s\S]*\}').firstMatch(text);
    if (jsonMatch != null) {
      return _decodeJson(jsonMatch.group(0)!);
    }

    throw const FormatException('No valid JSON found in response');
  }

  dynamic _decodeJson(String text) {
    return jsonDecode(text) as Map<String, dynamic>;
  }
}
