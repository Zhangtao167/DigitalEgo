import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'base_agent.dart';
import '../services/llm_service.dart';

/// Web search agent that uses Kimi's built-in $web_search tool
/// for answering questions requiring up-to-date information.
class WebSearchAgent extends BaseAgent {
  final LlmService llm;

  WebSearchAgent({required this.llm})
      : super(
          name: 'Web Search',
          description: 'Search the web for up-to-date information',
        );

  @override
  Future<AgentResult> execute(AgentInput input) async {
    try {
      final apiConfig = llm.config;
      final isKimi = apiConfig.baseUrl.contains('moonshot');

      if (isKimi) {
        return await _kimiWebSearch(input);
      } else {
        return await _promptBasedSearch(input);
      }
    } catch (e) {
      return await _promptBasedSearch(input);
    }
  }

  /// Kimi web search using the $web_search builtin_function tool.
  /// Flow: 1) Send request → get tool_calls → 2) Send args back → get final answer.
  Future<AgentResult> _kimiWebSearch(AgentInput input) async {
    final apiConfig = llm.config;
    final messages = <Map<String, dynamic>>[
      {
        'role': 'system',
        'content': 'You are a helpful assistant with web search capability. '
            'Use web search to find the latest information when needed. '
            'Always cite your sources. Respond in the same language the user uses.',
      },
    ];

    for (final msg in input.chatHistory.reversed.take(4).toList().reversed) {
      messages.add(msg);
    }
    messages.add({'role': 'user', 'content': input.userMessage});

    // Loop to handle tool_calls (may need multiple rounds)
    String? finishReason;
    String finalContent = '';
    const timeout = Duration(seconds: 60);

    final client = HttpClient();
    client.connectionTimeout = timeout;
    try {
      for (int round = 0; round < 5; round++) {
        final request = await client.postUrl(
          Uri.parse('${apiConfig.baseUrl}/chat/completions'),
        );
        request.headers.set('Content-Type', 'application/json');
        request.headers.set('Authorization', 'Bearer ${apiConfig.apiKey}');

        request.add(utf8.encode(jsonEncode({
          'model': apiConfig.modelName,
          'messages': messages,
          'tools': [
            {
              'type': 'builtin_function',
              'function': {'name': '\$web_search'},
            },
          ],
          'max_tokens': 4096,
          'temperature': 0.3,
        })));

        final response = await request.close().timeout(timeout);
        final responseBody = await response.transform(utf8.decoder).join();

        if (response.statusCode != 200) {
          throw Exception('Kimi API error (${response.statusCode}): $responseBody');
        }

        final json = jsonDecode(responseBody);
        final choice = json['choices'][0];
        finishReason = choice['finish_reason'] as String?;
        final message = choice['message'] as Map<String, dynamic>;

        if (finishReason == 'stop') {
          finalContent = message['content'] as String? ?? '';
          break;
        }

        if (finishReason == 'tool_calls') {
          // Add assistant message back to context
          messages.add(message);

          // Process each tool call
          final toolCalls = message['tool_calls'] as List<dynamic>? ?? [];
          for (final toolCall in toolCalls) {
            final toolCallId = toolCall['id'] as String;
            final toolCallName = toolCall['function']['name'] as String;
            final toolCallArgs = toolCall['function']['arguments'] as String;

            if (toolCallName == '\$web_search') {
              // For Kimi's builtin $web_search, return arguments as-is
              final args = jsonDecode(toolCallArgs);
              messages.add({
                'role': 'tool',
                'tool_call_id': toolCallId,
                'name': toolCallName,
                'content': jsonEncode(args),
              });
            } else {
              messages.add({
                'role': 'tool',
                'tool_call_id': toolCallId,
                'name': toolCallName,
                'content': jsonEncode({'error': 'Unknown tool: $toolCallName'}),
              });
            }
          }
          continue;
        }

        // Other finish reasons (length, etc.)
        finalContent = message['content'] as String? ?? '';
        break;
      }
    } finally {
      client.close();
    }

    if (finalContent.isEmpty) {
      throw Exception('No content in web search response');
    }

    return AgentResult(
      message: finalContent,
      metadata: {'search_method': 'kimi_web_search'},
    );
  }

  /// Prompt-based search for non-Kimi providers
  Future<AgentResult> _promptBasedSearch(AgentInput input) async {
    final systemPrompt = '''You are a web search assistant. The user is asking a question that may require up-to-date information.

Since you cannot directly access the internet, provide the best answer you can based on your knowledge. If the information might be outdated, clearly state that and suggest the user verify with a web search.

Be helpful and respond in the same language the user uses.''';

    final messages = <Map<String, String>>[];
    for (final msg in input.chatHistory.reversed.take(4).toList().reversed) {
      messages.add(msg);
    }
    messages.add({'role': 'user', 'content': input.userMessage});

    final response = await llm.chat(
      messages,
      systemPrompt: systemPrompt,
      temperature: 0.5,
    );

    return AgentResult(
      message: response,
      metadata: {'search_method': 'prompt_based'},
    );
  }
}
