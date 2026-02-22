import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'base_agent.dart';
import '../services/llm_service.dart';

/// Agent that searches user's knowledge base files and answers questions with file context
class KnowledgeBaseAgent extends BaseAgent {
  final LlmService llm;

  KnowledgeBaseAgent({required this.llm})
      : super(
          name: 'Knowledge Base QA',
          description: 'Answers questions using personal knowledge base files',
        );

  /// Supported file extensions for knowledge base search
  static const _textExtensions = ['.md', '.txt', '.json', '.csv', '.log'];

  @override
  Future<AgentResult> execute(AgentInput input) async {
    try {
      // Step 1: Search for relevant files
      final relevantFiles =
          await _findRelevantFiles(input.userMessage, input.storagePath);

      if (relevantFiles.isEmpty) {
        // No relevant files found, fall back to normal chat
        final messages = <Map<String, String>>[];
        for (final msg
            in input.chatHistory.reversed.take(6).toList().reversed) {
          messages.add(msg);
        }
        messages.add({'role': 'user', 'content': input.userMessage});

        final response = await llm.chat(
          messages,
          systemPrompt:
              'You are a personal knowledge assistant. The user asked about their personal files/knowledge base, '
              'but no relevant files were found in their storage at: ${input.storagePath}\n'
              'Let the user know you couldn\'t find relevant files and try to help anyway. '
              'Respond in the same language the user uses.',
        );
        return AgentResult(message: response);
      }

      // Step 2: Read file contents
      final fileContexts = <String>[];
      int totalChars = 0;
      const maxContextChars = 12000; // Limit context size

      for (final filePath in relevantFiles) {
        if (totalChars >= maxContextChars) break;
        try {
          final content = await File(filePath).readAsString();
          final truncated = content.length > 3000
              ? '${content.substring(0, 3000)}...(truncated)'
              : content;
          fileContexts.add(
              '--- File: ${_relativePath(filePath, input.storagePath)} ---\n$truncated');
          totalChars += truncated.length;
        } catch (_) {
          // Skip unreadable files
        }
      }

      // Step 3: Build prompt with file context and call LLM
      final fileContextStr = fileContexts.join('\n\n');
      final systemPrompt =
          'You are a personal knowledge assistant. The user\'s data is stored at: ${input.storagePath}\n\n'
          'Here are relevant files from the user\'s knowledge base:\n\n'
          '$fileContextStr\n\n'
          'Use these files to answer the user\'s question. '
          'When referencing information from files, mention the file path. '
          'Respond in the same language the user uses.';

      final messages = <Map<String, String>>[];
      for (final msg in input.chatHistory.reversed.take(4).toList().reversed) {
        messages.add(msg);
      }
      messages.add({'role': 'user', 'content': input.userMessage});

      final response = await llm.chat(messages, systemPrompt: systemPrompt);

      // Build file list for metadata
      final fileList = relevantFiles
          .map((f) => '`${_relativePath(f, input.storagePath)}`')
          .join(', ');

      return AgentResult(
        message: '$response\n\n---\n📚 Referenced files: $fileList',
        metadata: {
          'referenced_files': relevantFiles,
        },
      );
    } catch (e) {
      return AgentResult(message: 'Knowledge base query error: $e');
    }
  }

  /// Search for files relevant to the query
  Future<List<String>> _findRelevantFiles(
      String query, String storagePath) async {
    // Step 1: Use LLM to determine search keywords and target directories
    final searchPlan = await _getSearchPlan(query, storagePath);

    // Step 2: Scan files matching the plan
    final candidates = <_FileCandidate>[];
    final keywords =
        searchPlan['keywords'] as List<String>? ?? _extractKeywords(query);
    final targetDirs = searchPlan['directories'] as List<String>? ?? [''];

    for (final dirSuffix in targetDirs) {
      final dirPath = dirSuffix.isEmpty
          ? storagePath
          : p.join(storagePath, dirSuffix);
      final dir = Directory(dirPath);
      if (!await dir.exists()) continue;

      // For profile directory, include ALL files (they're small and few)
      final isProfileDir = dirSuffix == 'profile';

      await for (final entity in dir.list(recursive: true)) {
        if (entity is! File) continue;
        final ext = p.extension(entity.path).toLowerCase();
        if (!_textExtensions.contains(ext)) continue;

        // Limit total files scanned to prevent freezing
        if (candidates.length >= 200) break;

        if (isProfileDir) {
          // Profile files are always relevant when profile dir is targeted
          candidates.add(_FileCandidate(entity.path, 10.0));
          continue;
        }

        // Score file by name and content match
        final fileName = p.basename(entity.path).toLowerCase();
        double score = 0;

        for (final keyword in keywords) {
          final kw = keyword.toLowerCase();
          if (fileName.contains(kw)) {
            score += 5.0;
          }
        }

        // Quick content scan for small files
        try {
          final stat = await entity.stat();
          if (stat.size < 50000) {
            // Only scan files < 50KB
            final content = await entity.readAsString();
            final contentLower = content.toLowerCase();
            for (final keyword in keywords) {
              final kw = keyword.toLowerCase();
              if (contentLower.contains(kw)) {
                score += 2.0;
                // Bonus for multiple occurrences
                final count =
                    kw.allMatches(contentLower).length;
                if (count > 1) score += count.clamp(0, 5).toDouble();
              }
            }
          }
        } catch (_) {}

        if (score > 0) {
          candidates.add(_FileCandidate(entity.path, score));
        }
      }
    }

    // Sort by relevance score and return top results
    candidates.sort((a, b) => b.score.compareTo(a.score));
    return candidates.take(5).map((c) => c.path).toList();
  }

  /// Use LLM to generate a search plan
  Future<Map<String, dynamic>> _getSearchPlan(
      String query, String storagePath) async {
    try {
      // List top-level directories for context
      final dir = Directory(storagePath);
      final entries = await dir.list().toList();
      final dirNames = entries
          .whereType<Directory>()
          .map((d) => p.basename(d.path))
          .toList();
      final fileNames = entries
          .whereType<File>()
          .map((f) => p.basename(f.path))
          .toList();

      final response = await llm.chat(
        [
          {
            'role': 'user',
            'content': 'User query: "$query"\n\n'
                'Available directories: ${dirNames.join(", ")}\n'
                'Root files: ${fileNames.join(", ")}'
          }
        ],
        systemPrompt:
            'You help locate files in a personal knowledge base. Given the user query and the available directories/files, '
            'determine which keywords to search for and which directories to look in.\n\n'
            'Known directory descriptions:\n'
            '- profile/: User personal info files (interests, skills, personality, goals, basic_info, etc.)\n'
            '- notes/: User notes and knowledge files\n'
            '- schedules/: Daily schedule markdown files\n'
            '- daily/: Daily diary entries\n'
            '- files/: Saved files organized by category\n\n'
            'For queries about the user themselves (interests, skills, personality, goals, background, etc.), '
            'ALWAYS include "profile" in directories.\n\n'
            'Respond ONLY with JSON (no markdown):\n'
            '{"keywords": ["keyword1", "keyword2"], "directories": ["dir1", "dir2", ""]}\n\n'
            'Use empty string "" to include the root directory. Extract 2-5 meaningful search keywords from the query.',
        temperature: 0.1,
        maxTokens: 256,
      );

      String jsonStr = response.trim();
      if (jsonStr.startsWith('```')) {
        jsonStr = jsonStr.replaceAll(RegExp(r'```\w*\n?'), '').trim();
      }
      final json = jsonDecode(jsonStr) as Map<String, dynamic>;
      return {
        'keywords': (json['keywords'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList() ??
            _extractKeywords(query),
        'directories': (json['directories'] as List<dynamic>?)
                ?.map((e) => e.toString())
                .toList() ??
            [''],
      };
    } catch (_) {
      return {
        'keywords': _extractKeywords(query),
        'directories': [''],
      };
    }
  }

  /// Extract keywords from query as fallback
  List<String> _extractKeywords(String query) {
    final stopWords = {
      'the', 'a', 'an', 'is', 'are', 'was', 'were', 'be', 'been',
      'have', 'has', 'had', 'do', 'does', 'did', 'will', 'would',
      'could', 'should', 'may', 'might', 'can', 'shall',
      'i', 'me', 'my', 'we', 'our', 'you', 'your', 'he', 'she', 'it',
      'they', 'them', 'this', 'that', 'these', 'those',
      'what', 'which', 'who', 'whom', 'where', 'when', 'why', 'how',
      'in', 'on', 'at', 'to', 'for', 'of', 'with', 'by', 'from',
      'about', 'into', 'through', 'during', 'before', 'after',
      'and', 'or', 'but', 'not', 'no', 'if', 'then', 'else',
      '的', '了', '在', '是', '我', '有', '和', '就', '不', '人', '都',
      '一', '一个', '上', '也', '很', '到', '说', '要', '去', '你',
      '会', '着', '没有', '看', '好', '自己', '这',
      'find', 'show', 'tell', 'get', 'look', 'search',
      '找', '查', '看看', '告诉', '帮', '帮我',
    };

    return query
        .replaceAll(RegExp(r'[^\w\u4e00-\u9fff\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.length > 1 && !stopWords.contains(w.toLowerCase()))
        .take(5)
        .toList();
  }

  String _relativePath(String filePath, String storagePath) {
    if (filePath.startsWith(storagePath)) {
      return '~${filePath.substring(storagePath.length)}';
    }
    return filePath;
  }
}

class _FileCandidate {
  final String path;
  final double score;
  _FileCandidate(this.path, this.score);
}
