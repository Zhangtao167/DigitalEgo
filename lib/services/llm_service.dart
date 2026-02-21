import 'dart:async';
import 'dart:convert';
import 'dart:io';
import '../providers/settings_provider.dart';

/// Represents a content part that can be text or image data
class ContentPart {
  final String type; // 'text' or 'image'
  final String? text;
  final String? imagePath; // local file path
  final String? mimeType;
  final String? base64Data;

  ContentPart.text(String content)
      : type = 'text',
        text = content,
        imagePath = null,
        mimeType = null,
        base64Data = null;

  ContentPart.image(this.imagePath)
      : type = 'image',
        text = null,
        mimeType = _mimeTypeFromPath(imagePath!),
        base64Data = null;

  ContentPart._imageBase64(this.base64Data, this.mimeType)
      : type = 'image',
        text = null,
        imagePath = null;

  static String _mimeTypeFromPath(String path) {
    final ext = path.split('.').last.toLowerCase();
    switch (ext) {
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'png':
        return 'image/png';
      case 'gif':
        return 'image/gif';
      case 'webp':
        return 'image/webp';
      default:
        return 'image/jpeg';
    }
  }

  /// Load image file and encode to base64
  Future<ContentPart> toBase64() async {
    if (type != 'image' || imagePath == null) return this;
    final bytes = await File(imagePath!).readAsBytes();
    return ContentPart._imageBase64(base64Encode(bytes), mimeType);
  }
}

/// Represents a multi-modal message
class MultiModalMessage {
  final String role;
  final List<ContentPart> parts;

  MultiModalMessage({required this.role, required this.parts});

  /// Create a text-only message
  factory MultiModalMessage.text(String role, String content) {
    return MultiModalMessage(role: role, parts: [ContentPart.text(content)]);
  }

  bool get hasImages => parts.any((p) => p.type == 'image');
}

class LlmService {
  final ApiConfig config;
  static const _timeout = Duration(seconds: 60);

  LlmService(this.config);

  /// Create an HttpClient with timeout settings
  HttpClient _createClient() {
    final client = HttpClient();
    client.connectionTimeout = _timeout;
    return client;
  }

  /// Send text-only messages to the LLM
  Future<String> chat(
    List<Map<String, String>> messages, {
    String? systemPrompt,
    int maxTokens = 4096,
    double temperature = 0.7,
  }) async {
    if (config.providerName == 'Google') {
      return _callGemini(messages,
          systemPrompt: systemPrompt,
          maxTokens: maxTokens,
          temperature: temperature);
    } else {
      return _callOpenAiCompatible(messages,
          systemPrompt: systemPrompt,
          maxTokens: maxTokens,
          temperature: temperature);
    }
  }

  /// Send multi-modal messages (text + images) to the LLM
  Future<String> chatMultiModal(
    List<MultiModalMessage> messages, {
    String? systemPrompt,
    int maxTokens = 4096,
    double temperature = 0.7,
  }) async {
    if (config.providerName == 'Google') {
      return _callGeminiMultiModal(messages,
          systemPrompt: systemPrompt,
          maxTokens: maxTokens,
          temperature: temperature);
    } else {
      return _callOpenAiMultiModal(messages,
          systemPrompt: systemPrompt,
          maxTokens: maxTokens,
          temperature: temperature);
    }
  }

  // ── Gemini text-only ──────────────────────────────────────────

  Future<String> _callGemini(
    List<Map<String, String>> messages, {
    String? systemPrompt,
    int maxTokens = 4096,
    double temperature = 0.7,
  }) async {
    final url =
        '${config.baseUrl}/models/${config.modelName}:generateContent?key=${config.apiKey}';
    final client = _createClient();
    try {
      final request = await client.postUrl(Uri.parse(url));
      request.headers.set('Content-Type', 'application/json');

      final contents = messages.map((m) {
        return {
          'role': m['role'] == 'assistant' ? 'model' : 'user',
          'parts': [
            {'text': m['content'] ?? ''}
          ],
        };
      }).toList();

      final body = <String, dynamic>{
        'contents': contents,
        'generationConfig': {
          'maxOutputTokens': maxTokens,
          'temperature': temperature,
        },
      };

      if (systemPrompt != null) {
        body['systemInstruction'] = {
          'parts': [
            {'text': systemPrompt}
          ]
        };
      }

      request.add(utf8.encode(jsonEncode(body)));
      final response = await request.close().timeout(_timeout);
      final responseBody = await response.transform(utf8.decoder).join();

      if (response.statusCode == 200) {
        final json = jsonDecode(responseBody);
        final candidates = json['candidates'] as List<dynamic>?;
        if (candidates != null && candidates.isNotEmpty) {
          final parts = candidates[0]['content']['parts'] as List<dynamic>;
          return parts.map((p) => p['text'] as String).join();
        }
        return 'Empty response from Gemini.';
      } else {
        throw Exception(
            'Gemini API Error (${response.statusCode}): $responseBody');
      }
    } finally {
      client.close();
    }
  }

  // ── Gemini multi-modal ────────────────────────────────────────

  Future<String> _callGeminiMultiModal(
    List<MultiModalMessage> messages, {
    String? systemPrompt,
    int maxTokens = 4096,
    double temperature = 0.7,
  }) async {
    final url =
        '${config.baseUrl}/models/${config.modelName}:generateContent?key=${config.apiKey}';
    final client = _createClient();
    try {
      final request = await client.postUrl(Uri.parse(url));
      request.headers.set('Content-Type', 'application/json');

      final contents = <Map<String, dynamic>>[];
      for (final msg in messages) {
        final parts = <Map<String, dynamic>>[];
        for (final part in msg.parts) {
          if (part.type == 'text') {
            parts.add({'text': part.text ?? ''});
          } else if (part.type == 'image') {
            final b64Part = await part.toBase64();
            parts.add({
              'inline_data': {
                'mime_type': b64Part.mimeType,
                'data': b64Part.base64Data,
              }
            });
          }
        }
        contents.add({
          'role': msg.role == 'assistant' ? 'model' : 'user',
          'parts': parts,
        });
      }

      final body = <String, dynamic>{
        'contents': contents,
        'generationConfig': {
          'maxOutputTokens': maxTokens,
          'temperature': temperature,
        },
      };

      if (systemPrompt != null) {
        body['systemInstruction'] = {
          'parts': [
            {'text': systemPrompt}
          ]
        };
      }

      request.add(utf8.encode(jsonEncode(body)));
      final response = await request.close().timeout(_timeout);
      final responseBody = await response.transform(utf8.decoder).join();

      if (response.statusCode == 200) {
        final json = jsonDecode(responseBody);
        final candidates = json['candidates'] as List<dynamic>?;
        if (candidates != null && candidates.isNotEmpty) {
          final parts = candidates[0]['content']['parts'] as List<dynamic>;
          return parts.map((p) => p['text'] as String).join();
        }
        return 'Empty response from Gemini.';
      } else {
        throw Exception(
            'Gemini API Error (${response.statusCode}): $responseBody');
      }
    } finally {
      client.close();
    }
  }

  // ── OpenAI-compatible text-only ───────────────────────────────

  Future<String> _callOpenAiCompatible(
    List<Map<String, String>> messages, {
    String? systemPrompt,
    int maxTokens = 4096,
    double temperature = 0.7,
  }) async {
    final url = '${config.baseUrl}/chat/completions';
    final client = _createClient();
    try {
      final request = await client.postUrl(Uri.parse(url));

      request.headers.set('Content-Type', 'application/json');
      if (config.providerName == 'Anthropic') {
        request.headers.set('x-api-key', config.apiKey);
        request.headers.set('anthropic-version', '2023-06-01');
      } else {
        request.headers.set('Authorization', 'Bearer ${config.apiKey}');
      }

      final msgList = <Map<String, String>>[];
      if (systemPrompt != null) {
        msgList.add({'role': 'system', 'content': systemPrompt});
      }
      msgList.addAll(messages);

      final body = jsonEncode({
        'model': config.modelName,
        'messages': msgList,
        'max_tokens': maxTokens,
        'temperature': temperature,
      });

      request.add(utf8.encode(body));
      final response = await request.close().timeout(_timeout);
      final responseBody = await response.transform(utf8.decoder).join();

      if (response.statusCode == 200) {
        final json = jsonDecode(responseBody);
        if (json['choices'] != null && json['choices'].isNotEmpty) {
          return json['choices'][0]['message']['content'] as String;
        }
        if (json['content'] != null && json['content'].isNotEmpty) {
          return json['content'][0]['text'] as String;
        }
        return 'Unexpected response format.';
      } else {
        throw Exception(
            'API Error (${response.statusCode}): $responseBody');
      }
    } finally {
      client.close();
    }
  }

  // ── OpenAI-compatible multi-modal ─────────────────────────────

  Future<String> _callOpenAiMultiModal(
    List<MultiModalMessage> messages, {
    String? systemPrompt,
    int maxTokens = 4096,
    double temperature = 0.7,
  }) async {
    final url = '${config.baseUrl}/chat/completions';
    final client = _createClient();
    try {
      final request = await client.postUrl(Uri.parse(url));

      request.headers.set('Content-Type', 'application/json');
      if (config.providerName == 'Anthropic') {
        request.headers.set('x-api-key', config.apiKey);
        request.headers.set('anthropic-version', '2023-06-01');
      } else {
        request.headers.set('Authorization', 'Bearer ${config.apiKey}');
      }

      final msgList = <Map<String, dynamic>>[];
      if (systemPrompt != null) {
        msgList.add({'role': 'system', 'content': systemPrompt});
      }

      for (final msg in messages) {
        if (!msg.hasImages) {
          // Text-only message: use simple string content
          final textContent =
              msg.parts.where((p) => p.type == 'text').map((p) => p.text).join();
          msgList.add({'role': msg.role, 'content': textContent});
        } else {
          // Multi-modal message: use content array
          final contentParts = <Map<String, dynamic>>[];
          for (final part in msg.parts) {
            if (part.type == 'text') {
              contentParts.add({'type': 'text', 'text': part.text ?? ''});
            } else if (part.type == 'image') {
              final b64Part = await part.toBase64();
              if (config.providerName == 'Anthropic') {
                contentParts.add({
                  'type': 'image',
                  'source': {
                    'type': 'base64',
                    'media_type': b64Part.mimeType,
                    'data': b64Part.base64Data,
                  }
                });
              } else {
                contentParts.add({
                  'type': 'image_url',
                  'image_url': {
                    'url':
                        'data:${b64Part.mimeType};base64,${b64Part.base64Data}',
                  }
                });
              }
            }
          }
          msgList.add({'role': msg.role, 'content': contentParts});
        }
      }

      final body = jsonEncode({
        'model': config.modelName,
        'messages': msgList,
        'max_tokens': maxTokens,
        'temperature': temperature,
      });

      request.add(utf8.encode(body));
      final response = await request.close().timeout(_timeout);
      final responseBody = await response.transform(utf8.decoder).join();

      if (response.statusCode == 200) {
        final json = jsonDecode(responseBody);
        if (json['choices'] != null && json['choices'].isNotEmpty) {
          return json['choices'][0]['message']['content'] as String;
        }
        if (json['content'] != null && json['content'].isNotEmpty) {
          return json['content'][0]['text'] as String;
        }
        return 'Unexpected response format.';
      } else {
        throw Exception(
            'API Error (${response.statusCode}): $responseBody');
      }
    } finally {
      client.close();
    }
  }
}
