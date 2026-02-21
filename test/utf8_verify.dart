// Quick verification that Chinese text works with Kimi API after UTF-8 fix
// Run: dart run test/utf8_verify.dart

import 'dart:convert';
import 'dart:io';

void main() async {
  print('=== UTF-8 Encoding Verification ===\n');

  final testCases = [
    '你好，你是谁？',
    '帮我添加明天下午3点开会的日程',
    '记一下笔记：今天学了Flutter开发',
    'Hello mixed 中英文 test',
  ];

  final client = HttpClient();
  int passed = 0;

  for (final text in testCases) {
    print('Testing: "$text"');
    try {
      final request = await client.postUrl(
        Uri.parse('https://api.moonshot.cn/v1/chat/completions'),
      );
      request.headers.set('Content-Type', 'application/json');
      request.headers.set(
        'Authorization',
        'Bearer sk-EqgYekQLAayZI8M7GKY9fQrwB73wbOEZEUg3E6S9WmJhvrA5',
      );

      // Use the FIXED method: request.add(utf8.encode(...))
      request.add(utf8.encode(jsonEncode({
        'model': 'moonshot-v1-auto',
        'messages': [
          {'role': 'user', 'content': text}
        ],
        'max_tokens': 100,
        'temperature': 0.1,
      })));

      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();

      if (response.statusCode == 200) {
        final json = jsonDecode(body);
        final content = json['choices'][0]['message']['content'] as String;
        final preview = content.length > 60 ? '${content.substring(0, 60)}...' : content;
        print('  PASS - Response: "$preview"');
        passed++;
      } else {
        print('  FAIL - HTTP ${response.statusCode}: $body');
      }
    } catch (e) {
      print('  FAIL - Error: $e');
    }
    print('');
  }

  client.close();
  print('Result: $passed/${testCases.length} passed');
  print('\n=== Done ===');
}
