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
│   ├── schedule_screen.dart # Schedule management with reorderable items, time ranges
│   ├── profile_screen.dart  # Dual-tab: Profile cards + File browser
│   └── settings_screen.dart # API config, storage settings, connection test
├── providers/             # State management
│   ├── settings_provider.dart  # API keys, storage path, ApiConfig equality
│   ├── chat_provider.dart      # Chat sessions, messages, retry, cancel, persistent AgentRouter
│   └── schedule_provider.dart  # Schedule data
├── agents/                # AI Agent system
│   ├── base_agent.dart         # Base classes, enums, AgentInput/AgentResult
│   ├── agent_router.dart       # Intent → Agent routing (confidence check, auto-selects agents)
│   ├── intent_agent.dart       # Intent recognition via LLM
│   ├── file_agent.dart         # File CRUD operations (with directory delete safety)
│   ├── schedule_agent.dart     # Schedule management (basic, time range support)
│   ├── advanced_schedule_agent.dart # PDF parsing + smart schedule planning
│   ├── knowledge_agent.dart    # Knowledge base QA (search files as context)
│   ├── notes_agent.dart        # Auto notes from conversation
│   ├── personal_info_agent.dart # Auto-update profile (empty response guard)
│   ├── web_search_agent.dart   # Web search via Kimi tools or prompt-based
│   └── daily_diary_agent.dart  # Daily diary with Vision API photo recognition
├── services/
│   ├── llm_service.dart   # LLM API wrapper (text + multi-modal, 60s timeout)
│   └── pdf_generator.dart # Travel diary PDF generation (CJK support)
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
12. Schedule management agent (add/update/delete/query, time ranges)
13. Advanced schedule agent (PDF conference parsing + interest-based planning)
14. Web search agent (Kimi $web_search tool + prompt fallback)
15. Schedule auto-refresh after chat agent operations
16. Attachments copied to session directory for persistence
17. Profile screen: dual-tab (My Profile cards + Files browser), 8 categories, Markdown rendering, edit
18. Cancel loading button (abort stuck requests)
19. Retry button for failed messages (re-sends last user message, error highlighting)
20. Persistent AgentRouter across messages (preserves NotesAgent state)
21. HTTP timeout (60s) on all LLM API calls
22. Duplicate attachment prevention
23. File existence check before navigation
24. API connection test button in Settings (shows OK/error with details)
25. Intent confidence check (< 0.6 → fallback to normal chat)
26. FileAgent directory delete safety (requires explicit "folder" mention)
27. PersonalInfoAgent empty response guard (prevents profile overwrite)
28. Schedule date picker dynamic range (±3-5 years from now)
29. Stable Dismissible keys for schedule items (prevents reorder bugs)
30. KnowledgeAgent scan limit (max 200 files to prevent freeze)
31. API key visibility toggle in Settings (show/hide)
32. Base URL validation in Settings (Uri.tryParse check)
33. Storage path warning banner in Chat (when not configured)
34. Attachment filename preview (shows name instead of just extension)
35. FileAgent path traversal prevention (canonicalize + storagePath check)
36. ChatProvider session switch race condition guard
37. PersonalInfoAgent enhanced no-op detection (common "no update" phrases)
38. Attachment file size limit (20MB max, with SnackBar warning)
39. DailyDiaryAgent: daily diary with photo recognition (meal/exercise/sleep tracking)
40. Image messages route to diary agent when diary intent detected (recognizeIntent pre-check)
41. Daily directory structure ({storagePath}/daily/{YYYY-MM-DD}/diary.md)
42. Voice input via speech_to_text (mic button in chat input bar, 30s listen, dictation mode)
43. Audio recording via record package (attachment menu, .m4a format, red recording indicator)
44. Multi-modal vision: per-provider auto model switching (Moonshot→vision-preview, OpenAI→gpt-4o, Gemini/Claude native, DeepSeek=unsupported)
45. AgentRouter pre-intent PDF detection (PDF attachments bypass intent recognition → AdvancedScheduleAgent)
46. IntentAgent enhanced disambiguation (PDF+会议/日程 → schedule_management)
47. Image messages: direct multi-modal vision (no pre-intent — saves API call, vision model sees image for smarter decisions)
48. Multi-modal action tags: [DIARY_ENTRY], [SCHEDULE_DATA], [FILE_SAVE] — vision model detects actions from image content
49. Post-process schedule/file-save from image tags (async write to schedule files, copy images to files/)
48. Enhanced file preview: image zoom/pan (InteractiveViewer), PDF text extraction, media info display
49. iOS camera/photo permissions (NSCameraUsageDescription, NSPhotoLibraryUsageDescription)
50. Token usage monitoring in Settings (prompt/completion/total tokens, API call count, persistent, reset)
51. KnowledgeAgent profile search fix: action space intent routing + profile dir loads all files unconditionally
52. Diary diet table format: markdown tables for meal entries (| Time | Description | Photo |)
53. Multi-modal response file paths: clickable paths after diary/schedule/file-save operations
54. Chat modes: Daily (default) + Recording (trip recording with organized media storage)
55. Recording session: auto-copies images/audio to recordings/{tripName}/{photos,audio,files}/
56. Travel diary PDF generation: "生成旅行日记" triggers PDF export with embedded images (pdf package, system CJK fonts)
57. Weekly diary summary: "本周总结"/"weekly summary" aggregates week's diet/exercise/sleep, LLM generates health advice, saves to daily/weekly/YYYY-WXX.md
58. Diary sync persistence: _processMultiModalResponse awaits diary file write before showing success message (fixes fire-and-forget bug)
59. Clickable file paths + directory navigation: full relative paths in ActionChips, onTapLink for markdown URLs, _DirectoryViewerScreen for folder browsing
60. File editing in browser: _FileViewerScreen (chat + profile) converted to StatefulWidget with edit/save/cancel toggle (MarkdownBody ↔ TextField)
61. Schedule detail screen: tappable schedule cards → _ScheduleDetailScreen with view/edit/delete (title, time picker, location, description)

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
# Sync lib/, test/, integration_test/, pubspec.yaml, Info.plist
rsync -av --delete --exclude='.git' --exclude='build' --exclude='.dart_tool' --exclude='ios/Pods' --exclude='ios/Podfile.lock' --exclude='.idea' "SOURCE/lib/" ~/Projects/DigitalEgo/lib/
rsync -av --delete "SOURCE/test/" ~/Projects/DigitalEgo/test/
rsync -av --delete "SOURCE/integration_test/" ~/Projects/DigitalEgo/integration_test/
cp "SOURCE/pubspec.yaml" ~/Projects/DigitalEgo/pubspec.yaml
cp "SOURCE/ios/Runner/Info.plist" ~/Projects/DigitalEgo/ios/Runner/Info.plist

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
- **test/feature_test.dart**: Automated feature verification (131 checks) — intent recognition (action space), knowledge search, multi-turn context, PDF schedule parsing, diary system, schedule CRUD, vision model selection (18 checks), real Moonshot vision API test, multi-modal action tag extraction (16 checks), improved intent recognition (5 scenarios), vision+diary tag detection, action space personal queries (4 checks), diary table format (7 checks), session mode serialization (6 checks), travel diary request detection (5 checks), weekly summary detection & week number (9 checks). Run: `dart run test/feature_test.dart`
- **integration_test/app_test.dart**: Single walkthrough (page nav, profile tabs, settings, chat input, schedule nav)
- **integration_test/full_test.dart**: Full walkthrough with API call (nav, Chinese chat + LLM response, drawer, schedule add)
- **integration_test/extended_test.dart**: Extended walkthrough (profile, settings details, schedule nav, chat + cancel)
- **test/quick_api_test.dart**: Direct Kimi API connectivity test
- Tests use single-testWidgets pattern to avoid Flutter integration test state leak
- All tests passing as of Feb 2026 (feature_test 131/131, E2E 3/3)
- PDF E2E verified: read_pdf_text extracts Chinese PDF → LLM analyzes → schedule files created

## Known Issues
- OneDrive path contains Chinese chars (西湖大学) which breaks Xcode CodeSign
- Must build from ~/Projects/DigitalEgo instead
- After `flutter clean`, need `flutter pub get` to regenerate Generated.xcconfig
