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

  /// Action space for intent recognition.
  /// To add a new intent: add a row to the table + add params spec below.
  static const _systemPrompt = '''You are an intent recognition system for a personal digital twin app. The user has stored personal files (profile, notes, schedules, diary) on this device. Analyze the user's message and select the best matching action from the ACTION SPACE below.

Respond ONLY with a JSON object (no markdown, no code block):
{"intent": "<action_id>", "confidence": <0.0-1.0>, "reasoning": "<brief>", "params": {}}

## ACTION SPACE

| action_id | Description | Use when |
|-----------|-------------|----------|
| knowledge_query | Retrieve info from user's stored files, notes, or personal profile | User wants to look up, query, or learn about information they have saved — including their own profile data (interests, skills, goals, background, research direction). "介绍我的兴趣", "查一下笔记", "我的目标是什么", "about me" |
| file_operation | Create, save, edit, delete, or move files | User explicitly wants to manage files. "保存文件", "删除", "create a file" |
| schedule_management | Add, update, delete, or query schedule/calendar/todo items; analyze conference PDF schedules | User mentions dates, events, meetings, reminders, or schedule documents. "明天3点开会", "帮我安排", "分析会议日程PDF" |
| daily_diary | Record, modify, or update daily life entries: meals, exercise, sleep, activities, mood, diary; generate weekly health summary | User is logging, modifying, or correcting what they did/ate/felt today, OR asking for a weekly summary. "今天午餐吃了面", "修改晚餐", "把早餐改为", "记录运动", "写日记", "本周总结", "weekly summary", "这周吃得怎么样" |
| web_search | Search the internet for external/current information | User needs info not in their local files — news, real-time data, external facts. "搜一下最新新闻", "look up current weather" |
| profile_update | Update the user's personal profile information | User is TELLING you new info about themselves to store. "我叫张涛", "我喜欢AI", "update my profile" |
| note_taking | Toggle the auto note-taking feature on/off | ONLY when user explicitly says start/stop taking notes. "开始记笔记", "停止记笔记" |
| normal_chat | General conversation, greetings, questions, anything else | Default fallback — chitchat, general questions, or anything that doesn't fit above. "你好", "什么是机器学习" |

## PARAMS (extract when applicable)
- file_operation: {"action": "save/create/delete/move/edit", "target_hint": "..."}
- schedule_management: {"action": "add/update/delete/query/complete", "date_hint": "...", "content_hint": "..."}
- note_taking: {"action": "start/stop", "topic_hint": "..."}
- daily_diary: {"action": "add/modify", "section": "diet/exercise/sleep/activity/thought/weekly_summary", "content_hint": "..."}

Choose the SINGLE best match. When uncertain, prefer the more specific action over normal_chat.''';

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
      case 'daily_diary':
        return UserIntent.dailyDiary;
      default:
        return UserIntent.normalChat;
    }
  }
}
