# DigitalEgo - Project Rules

## Project Overview
Personal Digital Twin system built with Flutter (iOS + Android).

## Architecture
- **Framework**: Flutter 3.41.1, Dart 3.11.0
- **State Management**: Provider
- **AI Backend**: Multi-provider LLM support (Kimi/Moonshot default, Google Gemini, OpenAI, Anthropic, DeepSeek, Qwen, Zhipu, Custom)
- **Multi-modal**: Vision API support for image understanding (Gemini, OpenAI, Anthropic formats)

## Directory Structure
```
lib/
├── main.dart              # App entry point
├── screens/               # UI screens
│   ├── home_screen.dart   # Bottom nav + page routing
│   ├── chat_screen.dart   # Chat UI with session mgmt, multi-modal input, @file ref, retry
│   ├── schedule_screen.dart # Schedule management with reorderable items
│   ├── profile_screen.dart  # Dual-tab: Profile cards + File browser
│   └── settings_screen.dart # API config, storage settings
├── providers/             # State management
│   ├── settings_provider.dart  # API keys, storage path, ApiConfig equality
│   ├── chat_provider.dart      # Chat sessions, messages, retry, cancel, persistent AgentRouter
│   └── schedule_provider.dart  # Schedule data
├── agents/                # AI Agent system
│   ├── base_agent.dart         # Base classes, enums, AgentInput/AgentResult
│   ├── agent_router.dart       # Intent → Agent routing (auto-selects advanced agents)
│   ├── intent_agent.dart       # Intent recognition via LLM
│   ├── file_agent.dart         # File CRUD operations
│   ├── schedule_agent.dart     # Schedule management (basic)
│   ├── advanced_schedule_agent.dart # PDF parsing + smart schedule planning
│   ├── knowledge_agent.dart    # Knowledge base QA (search files as context)
│   ├── notes_agent.dart        # Auto notes from conversation
│   ├── personal_info_agent.dart # Auto-update profile from conversation
│   └── web_search_agent.dart   # Web search via Kimi tools or prompt-based
├── services/
│   └── llm_service.dart   # LLM API wrapper (text + multi-modal, 60s timeout)
```

## Key Features Implemented
1. Multi-LLM provider settings (8+ providers)
2. Chat with session management (create, rename, switch, delete)
3. Multi-modal input: image picker, camera, file picker, clipboard paste
4. Vision API: images sent to LLM for understanding
5. @file reference with search overlay
6. File path highlighting with click-to-navigate in assistant messages
7. Agent system: intent recognition → route to specialized agents
8. Knowledge base QA agent (file search + context)
9. Auto notes agent (start/stop note-taking from chat)
10. Personal info agent (background auto-update profile from conversation)
11. File operations agent (CRUD, save uploaded files)
12. Schedule management agent (add/update/delete/query)
13. Advanced schedule agent (PDF conference parsing + interest-based planning)
14. Web search agent (Kimi $web_search tool + prompt fallback)
15. Schedule auto-refresh after chat agent operations
16. Attachments copied to session directory for persistence
17. Profile screen: dual-tab (My Profile cards + Files browser), 8 profile categories with Markdown rendering, edit support
18. Cancel loading button (abort stuck requests)
19. Retry button for failed messages (re-sends last user message)
20. Persistent AgentRouter across messages (preserves NotesAgent state)
21. HTTP timeout (60s) on all LLM API calls
22. Duplicate attachment prevention
23. File existence check before navigation

## Development Rules
1. Analysis reports in Chinese, code/comments in English
2. Build path: ~/Projects/DigitalEgo (symlink workaround for Chinese path Xcode issue)
3. Always run `flutter analyze` before committing
4. Default API: Kimi/Moonshot (moonshot-v1-auto)
5. iOS minimum deployment target: 15.0
6. No test files unless explicitly needed
7. Update this doc when architecture changes
8. Use `request.add(utf8.encode(...))` instead of `request.write()` for HTTP bodies (UTF-8 encoding)

## Build & Run
```bash
# Sync source to build path (avoid Chinese path Xcode CodeSign issue)
rsync -av --delete --exclude='.git' --exclude='build' --exclude='.dart_tool' --exclude='ios/Pods' --exclude='ios/Podfile.lock' --exclude='.idea' "SOURCE/lib/" ~/Projects/DigitalEgo/lib/

# Analyze
cd ~/Projects/DigitalEgo && flutter analyze

# Run on iOS simulator
cd ~/Projects/DigitalEgo && flutter run -d "iPhone 16 Pro"

# Integration tests
cd ~/Projects/DigitalEgo && flutter test integration_test/app_test.dart -d "iPhone 16 Pro"
cd ~/Projects/DigitalEgo && flutter test integration_test/full_test.dart -d "iPhone 16 Pro"
cd ~/Projects/DigitalEgo && flutter test integration_test/extended_test.dart -d "iPhone 16 Pro"
```

## Testing
- **integration_test/app_test.dart**: 3 basic tests (page nav, create chat, settings)
- **integration_test/full_test.dart**: 5 comprehensive tests (nav, Chinese chat+API, schedule add, session drawer, cancel loading)
- **integration_test/extended_test.dart**: 4 extended tests (profile tabs, chat-schedule agent, settings details, schedule date nav)
- **test/quick_api_test.dart**: Direct Kimi API connectivity test

## Known Issues
- OneDrive path contains Chinese chars (西湖大学) which breaks Xcode CodeSign
- Must build from ~/Projects/DigitalEgo instead
