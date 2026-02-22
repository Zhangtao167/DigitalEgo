import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:provider/provider.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../providers/chat_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/schedule_provider.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FocusNode _focusNode = FocusNode();
  final List<String> _pendingAttachments = [];
  bool _initialized = false;

  // @ file reference state
  String _fileSearchQuery = '';
  List<FileSystemEntity> _fileSearchResults = [];
  final LayerLink _inputLayerLink = LayerLink();
  OverlayEntry? _filePickerOverlay;

  @override
  void initState() {
    super.initState();
    _textController.addListener(_onTextChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final settings = context.watch<SettingsProvider>();
    if (!_initialized && settings.storagePath.isNotEmpty) {
      _initialized = true;
      final chatProvider = context.read<ChatProvider>();
      final scheduleProvider = context.read<ScheduleProvider>();
      chatProvider.setScheduleProvider(scheduleProvider);
      chatProvider.init(settings.storagePath);
      scheduleProvider.init(settings.storagePath);
    }
  }

  @override
  void dispose() {
    _textController.removeListener(_onTextChanged);
    _textController.dispose();
    _scrollController.dispose();
    _focusNode.dispose();
    _removeFilePickerOverlay();
    super.dispose();
  }

  // ── @ file reference logic ──────────────────────────────────

  void _onTextChanged() {
    final text = _textController.text;
    final cursorPos = _textController.selection.baseOffset;
    if (cursorPos < 0) return;

    final textBefore = text.substring(0, cursorPos);
    final lastAtIndex = textBefore.lastIndexOf('@');

    if (lastAtIndex >= 0 &&
        (lastAtIndex == 0 ||
            textBefore[lastAtIndex - 1] == ' ' ||
            textBefore[lastAtIndex - 1] == '\n')) {
      final queryPart = textBefore.substring(lastAtIndex + 1);
      if (!queryPart.contains(' ') && !queryPart.contains('\n')) {
        _fileSearchQuery = queryPart;
        _showFilePickerOverlay();
        _searchFiles(queryPart);
        return;
      }
    }

    _removeFilePickerOverlay();
  }

  Future<void> _searchFiles(String query) async {
    final storagePath = context.read<SettingsProvider>().storagePath;
    if (storagePath.isEmpty) return;

    final dir = Directory(storagePath);
    if (!await dir.exists()) return;

    final results = <FileSystemEntity>[];
    try {
      await for (final entity in dir.list(recursive: true)) {
        final name = p.basename(entity.path).toLowerCase();
        if (query.isEmpty || name.contains(query.toLowerCase())) {
          results.add(entity);
          if (results.length >= 15) break;
        }
      }
    } catch (_) {}

    if (!mounted) return;
    setState(() {
      _fileSearchResults = results;
    });
    _filePickerOverlay?.markNeedsBuild();
  }

  void _showFilePickerOverlay() {
    if (_filePickerOverlay != null) return;
    _filePickerOverlay = OverlayEntry(
      builder: (ctx) => _buildFilePickerDropdown(),
    );
    Overlay.of(context).insert(_filePickerOverlay!);
  }

  void _removeFilePickerOverlay() {
    _filePickerOverlay?.remove();
    _filePickerOverlay = null;
    _fileSearchResults = [];
  }

  Widget _buildFilePickerDropdown() {
    final storagePath = context.read<SettingsProvider>().storagePath;
    return Positioned(
      width: MediaQuery.of(context).size.width - 16,
      child: CompositedTransformFollower(
        link: _inputLayerLink,
        showWhenUnlinked: false,
        offset: const Offset(0, -8),
        targetAnchor: Alignment.topLeft,
        followerAnchor: Alignment.bottomLeft,
        child: Material(
          elevation: 8,
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 250),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      Icon(Icons.search,
                          size: 16,
                          color: Theme.of(context).colorScheme.primary),
                      const SizedBox(width: 8),
                      Text(
                        'Files${_fileSearchQuery.isNotEmpty ? ': "$_fileSearchQuery"' : ''}',
                        style:
                            Theme.of(context).textTheme.labelMedium?.copyWith(
                                  color: Theme.of(context).colorScheme.primary,
                                ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: _fileSearchResults.isEmpty
                      ? const Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('No files found',
                              style: TextStyle(color: Colors.grey)),
                        )
                      : ListView.builder(
                          shrinkWrap: true,
                          padding: EdgeInsets.zero,
                          itemCount: _fileSearchResults.length,
                          itemBuilder: (context, index) {
                            final entity = _fileSearchResults[index];
                            final name = p.basename(entity.path);
                            final isDir = entity is Directory;
                            final relativePath =
                                entity.path.startsWith(storagePath)
                                    ? '~${entity.path.substring(storagePath.length)}'
                                    : entity.path;

                            return ListTile(
                              dense: true,
                              leading: Icon(
                                isDir ? Icons.folder : _getFileIcon(name),
                                size: 20,
                                color: isDir
                                    ? Theme.of(context).colorScheme.primary
                                    : null,
                              ),
                              title: Text(name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 14)),
                              subtitle: Text(relativePath,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 11)),
                              onTap: () => _selectFileReference(entity),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _selectFileReference(FileSystemEntity entity) {
    final text = _textController.text;
    final cursorPos = _textController.selection.baseOffset;
    final textBefore = text.substring(0, cursorPos);
    final lastAtIndex = textBefore.lastIndexOf('@');

    if (lastAtIndex >= 0) {
      final fileName = p.basename(entity.path);
      final newText =
          '${text.substring(0, lastAtIndex)}@$fileName ${text.substring(cursorPos)}';
      _textController.text = newText;
      _textController.selection = TextSelection.collapsed(
          offset: lastAtIndex + fileName.length + 2);

      if (!_pendingAttachments.contains(entity.path)) {
        setState(() {
          _pendingAttachments.add(entity.path);
        });
      }
    }

    _removeFilePickerOverlay();
    _focusNode.requestFocus();
  }

  IconData _getFileIcon(String name) {
    final ext = p.extension(name).toLowerCase();
    switch (ext) {
      case '.md':
      case '.txt':
        return Icons.description;
      case '.json':
        return Icons.data_object;
      case '.jpg':
      case '.jpeg':
      case '.png':
      case '.gif':
      case '.webp':
        return Icons.image;
      case '.pdf':
        return Icons.picture_as_pdf;
      case '.mp3':
      case '.wav':
      case '.m4a':
        return Icons.audiotrack;
      default:
        return Icons.insert_drive_file;
    }
  }

  // ── Attachment helpers ────────────────────────────────────────

  bool _isImagePath(String path) {
    final ext = p.extension(path).toLowerCase();
    return ['.jpg', '.jpeg', '.png', '.gif', '.webp'].contains(ext);
  }

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final image = await picker.pickImage(source: ImageSource.gallery);
    if (image != null && !_pendingAttachments.contains(image.path)) {
      setState(() {
        _pendingAttachments.add(image.path);
      });
    }
  }

  Future<void> _takePhoto() async {
    final picker = ImagePicker();
    final photo = await picker.pickImage(source: ImageSource.camera);
    if (photo != null && !_pendingAttachments.contains(photo.path)) {
      setState(() {
        _pendingAttachments.add(photo.path);
      });
    }
  }

  Future<void> _pickFile() async {
    final result = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (result != null) {
      const maxSizeBytes = 20 * 1024 * 1024; // 20 MB
      final tooLarge = <String>[];
      setState(() {
        for (final file in result.files) {
          final path = file.path;
          if (path == null) continue;
          if ((file.size) > maxSizeBytes) {
            tooLarge.add(file.name);
            continue;
          }
          if (!_pendingAttachments.contains(path)) {
            _pendingAttachments.add(path);
          }
        }
      });
      if (tooLarge.isNotEmpty && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Skipped (>20MB): ${tooLarge.join(", ")}'),
          ),
        );
      }
    }
  }

  /// Paste image from clipboard
  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (data?.text != null && data!.text!.isNotEmpty) {
      // Text paste - insert at cursor
      final text = _textController.text;
      final pos = _textController.selection.baseOffset;
      if (pos >= 0) {
        _textController.text =
            '${text.substring(0, pos)}${data.text}${text.substring(pos)}';
        _textController.selection =
            TextSelection.collapsed(offset: pos + data.text!.length);
      } else {
        _textController.text = '$text${data.text}';
        _textController.selection =
            TextSelection.collapsed(offset: _textController.text.length);
      }
      return;
    }

    // Try to get image from clipboard using platform channel
    try {
      final bytes = await _getClipboardImage();
      if (bytes != null) {
        final tempDir = await getTemporaryDirectory();
        final timestamp = DateTime.now().millisecondsSinceEpoch;
        final filePath = p.join(tempDir.path, 'clipboard_$timestamp.png');
        await File(filePath).writeAsBytes(bytes);
        setState(() {
          _pendingAttachments.add(filePath);
        });
      }
    } catch (_) {
      // Clipboard doesn't contain an image
    }
  }

  static const _clipboardChannel = MethodChannel('com.digitalego/clipboard');

  /// Get clipboard image bytes via iOS platform channel
  Future<Uint8List?> _getClipboardImage() async {
    try {
      final result = await _clipboardChannel.invokeMethod('getClipboardImage');
      if (result is Uint8List) return result;
      return null;
    } catch (_) {
      return null;
    }
  }

  void _navigateToFilePath(String filePath) {
    final file = File(filePath);
    if (!file.existsSync()) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('File not found: ${p.basename(filePath)}')),
      );
      return;
    }
    final ext = p.extension(filePath).toLowerCase();
    if (['.md', '.txt', '.json', '.csv'].contains(ext)) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => _FileViewerScreen(filePath: filePath),
        ),
      );
    } else if (['.jpg', '.jpeg', '.png', '.gif', '.webp'].contains(ext)) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => Scaffold(
            appBar: AppBar(title: Text(p.basename(filePath))),
            body: Center(child: Image.file(File(filePath))),
          ),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('File: $filePath')),
      );
    }
  }

  // ── Core chat logic ─────────────────────────────────────────

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendMessage() async {
    final text = _textController.text.trim();
    if (text.isEmpty && _pendingAttachments.isEmpty) return;

    _textController.clear();
    _removeFilePickerOverlay();
    final attachments = List<String>.from(_pendingAttachments);
    _pendingAttachments.clear();
    setState(() {});

    final apiConfig = context.read<SettingsProvider>().activeApiConfig;

    await context.read<ChatProvider>().sendMessage(
          text,
          attachments: attachments,
          apiConfig: apiConfig,
        );
    _scrollToBottom();
  }

  /// Retry the last failed message by resending the last user message
  Future<void> _retryLastMessage() async {
    final chatProvider = context.read<ChatProvider>();
    if (chatProvider.isLoading) return;

    // Find the last user message
    final messages = chatProvider.messages;
    ChatMessage? lastUserMsg;
    for (int i = messages.length - 1; i >= 0; i--) {
      if (messages[i].role == 'user') {
        lastUserMsg = messages[i];
        break;
      }
    }
    if (lastUserMsg == null) return;

    // Remove the error message
    chatProvider.removeLastAssistantMessage();

    final apiConfig = context.read<SettingsProvider>().activeApiConfig;
    await chatProvider.resendMessage(lastUserMsg, apiConfig: apiConfig);
    _scrollToBottom();
  }

  // ── Build methods ───────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final hasStorage = context.watch<SettingsProvider>().storagePath.isNotEmpty;
    return Scaffold(
      appBar: _buildAppBar(),
      drawer: _buildSessionDrawer(),
      body: Column(
        children: [
          if (!hasStorage)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              color: Colors.orange.shade100,
              child: Row(
                children: [
                  const Icon(Icons.warning_amber, color: Colors.orange, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Storage path not configured. Please set it in Settings.',
                      style: TextStyle(fontSize: 13, color: Colors.orange.shade900),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(child: _buildMessageList()),
          if (_pendingAttachments.isNotEmpty) _buildAttachmentPreview(),
          CompositedTransformTarget(
            link: _inputLayerLink,
            child: _buildInputBar(),
          ),
        ],
      ),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      title: Consumer<ChatProvider>(
        builder: (context, chat, _) {
          return GestureDetector(
            onTap: () {
              if (chat.currentSession != null) {
                _showRenameDialog(chat.currentSession!);
              }
            },
            child: Text(
              chat.currentSession?.name ?? 'Digital Ego',
              overflow: TextOverflow.ellipsis,
            ),
          );
        },
      ),
      actions: [
        IconButton(
          icon: const Icon(Icons.add),
          tooltip: 'New Chat',
          onPressed: () => context.read<ChatProvider>().createSession(),
        ),
      ],
    );
  }

  Widget _buildSessionDrawer() {
    return Drawer(
      child: Consumer<ChatProvider>(
        builder: (context, chat, _) {
          return Column(
            children: [
              DrawerHeader(
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Text(
                      'Chat History',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 8),
                    FilledButton.tonalIcon(
                      onPressed: () {
                        chat.createSession();
                        Navigator.pop(context);
                      },
                      icon: const Icon(Icons.add),
                      label: const Text('New Chat'),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: chat.sessions.isEmpty
                    ? const Center(child: Text('No chats yet'))
                    : ListView.builder(
                        itemCount: chat.sessions.length,
                        itemBuilder: (context, index) {
                          final session = chat.sessions[index];
                          final isActive =
                              session.id == chat.currentSession?.id;
                          return ListTile(
                            leading: Icon(
                              Icons.chat_bubble_outline,
                              color: isActive
                                  ? Theme.of(context).colorScheme.primary
                                  : null,
                            ),
                            title: Text(
                              session.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: isActive
                                  ? TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .primary,
                                      fontWeight: FontWeight.bold,
                                    )
                                  : null,
                            ),
                            selected: isActive,
                            trailing: PopupMenuButton<String>(
                              onSelected: (value) {
                                if (value == 'rename') {
                                  _showRenameDialog(session);
                                } else if (value == 'delete') {
                                  _showDeleteConfirmDialog(session);
                                }
                              },
                              itemBuilder: (_) => [
                                const PopupMenuItem(
                                  value: 'rename',
                                  child: Text('Rename'),
                                ),
                                const PopupMenuItem(
                                  value: 'delete',
                                  child: Text('Delete'),
                                ),
                              ],
                            ),
                            onTap: () {
                              chat.switchSession(session.id);
                              Navigator.pop(context);
                            },
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildMessageList() {
    return Consumer<ChatProvider>(
      builder: (context, chat, _) {
        if (chat.currentSession == null) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.chat_outlined,
                  size: 64,
                  color: Theme.of(context).colorScheme.outline,
                ),
                const SizedBox(height: 16),
                Text(
                  'Start a new conversation',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: Theme.of(context).colorScheme.outline,
                      ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: () => chat.createSession(),
                  icon: const Icon(Icons.add),
                  label: const Text('New Chat'),
                ),
              ],
            ),
          );
        }

        if (chat.messages.isEmpty) {
          return Center(
            child: Text(
              'Send a message to start chatting',
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    color: Theme.of(context).colorScheme.outline,
                  ),
            ),
          );
        }

        _scrollToBottom();
        return ListView.builder(
          controller: _scrollController,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          itemCount: chat.messages.length + (chat.isLoading ? 1 : 0),
          itemBuilder: (context, index) {
            if (index == chat.messages.length && chat.isLoading) {
              return _buildLoadingBubble();
            }
            return _buildMessageBubble(chat.messages[index]);
          },
        );
      },
    );
  }

  Widget _buildMessageBubble(ChatMessage message) {
    final isUser = message.role == 'user';
    final isError = !isUser && message.content.startsWith('Error: ');
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.8,
        ),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isUser
              ? Theme.of(context).colorScheme.primaryContainer
              : isError
                  ? Theme.of(context).colorScheme.errorContainer
                  : Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(16).copyWith(
            bottomRight: isUser ? const Radius.circular(4) : null,
            bottomLeft: !isUser ? const Radius.circular(4) : null,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (message.attachments.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _buildMessageAttachments(message.attachments),
              ),
            if (isUser)
              SelectableText(message.content)
            else
              _buildRichMessageContent(message.content),
            if (isError)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: SizedBox(
                  height: 28,
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      visualDensity: VisualDensity.compact,
                    ),
                    icon: Icon(Icons.refresh, size: 16,
                        color: Theme.of(context).colorScheme.error),
                    label: Text('Retry', style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.error)),
                    onPressed: () => _retryLastMessage(),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Build attachment display in message bubbles with image thumbnails
  Widget _buildMessageAttachments(List<String> attachments) {
    final images =
        attachments.where((path) => _isImagePath(path)).toList();
    final files =
        attachments.where((path) => !_isImagePath(path)).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (images.isNotEmpty)
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: images.map((path) {
              return GestureDetector(
                onTap: () => _navigateToFilePath(path),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Image.file(
                    File(path),
                    width: 150,
                    height: 150,
                    fit: BoxFit.cover,
                    errorBuilder: (_, e, st) => Container(
                      width: 150,
                      height: 150,
                      color: Colors.grey[300],
                      child: const Icon(Icons.broken_image, size: 40),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        if (files.isNotEmpty)
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: files.map((path) {
              return ActionChip(
                avatar: Icon(_getFileIcon(p.basename(path)), size: 16),
                label: Text(
                  p.basename(path),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                onPressed: () => _navigateToFilePath(path),
              );
            }).toList(),
          ),
      ],
    );
  }

  /// Build assistant message content with clickable file paths
  Widget _buildRichMessageContent(String content) {
    final pathPattern = RegExp(r'`(~?/[^`\n]+)`');
    final matches = pathPattern.allMatches(content).toList();

    if (matches.isEmpty) {
      return MarkdownBody(data: content, selectable: true);
    }

    final storagePath = context.read<SettingsProvider>().storagePath;
    final filePaths = <String>[];
    for (final match in matches) {
      var path = match.group(1)!;
      if (path.startsWith('~')) {
        path = path.replaceFirst('~', storagePath);
      }
      if (!filePaths.contains(path)) {
        filePaths.add(path);
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        MarkdownBody(data: content, selectable: true),
        if (filePaths.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              spacing: 4,
              runSpacing: 4,
              children: filePaths.map((filePath) {
                return ActionChip(
                  avatar: Icon(Icons.open_in_new,
                      size: 14,
                      color: Theme.of(context).colorScheme.primary),
                  label: Text(
                    p.basename(filePath),
                    style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.primary),
                  ),
                  onPressed: () => _navigateToFilePath(filePath),
                  visualDensity: VisualDensity.compact,
                );
              }).toList(),
            ),
          ),
      ],
    );
  }

  Widget _buildLoadingBubble() {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(16).copyWith(
            bottomLeft: const Radius.circular(4),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 12),
            Text(
              'Thinking...',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 14,
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: () => context.read<ChatProvider>().cancelLoading(),
              child: Icon(
                Icons.cancel_outlined,
                size: 20,
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAttachmentPreview() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        border: Border(
          top: BorderSide(
            color: Theme.of(context).colorScheme.outlineVariant,
            width: 0.5,
          ),
        ),
      ),
      child: SizedBox(
        height: 72,
        child: ListView.builder(
          scrollDirection: Axis.horizontal,
          itemCount: _pendingAttachments.length,
          itemBuilder: (context, index) {
            final path = _pendingAttachments[index];
            final isImage = _isImagePath(path);

            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Stack(
                children: [
                  if (isImage)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.file(
                        File(path),
                        width: 64,
                        height: 64,
                        fit: BoxFit.cover,
                        errorBuilder: (_, e, st) => Container(
                          width: 64,
                          height: 64,
                          color: Colors.grey[300],
                          child: const Icon(Icons.broken_image, size: 24),
                        ),
                      ),
                    )
                  else
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surfaceContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(_getFileIcon(p.basename(path)), size: 20),
                            const SizedBox(height: 2),
                            Text(
                              p.basenameWithoutExtension(path),
                              style: const TextStyle(fontSize: 8),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
                  // Remove button
                  Positioned(
                    top: 0,
                    right: 0,
                    child: GestureDetector(
                      onTap: () {
                        setState(() {
                          _pendingAttachments.removeAt(index);
                        });
                      },
                      child: Container(
                        width: 20,
                        height: 20,
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.error,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.close,
                            size: 14, color: Colors.white),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildInputBar() {
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 4,
              offset: const Offset(0, -2),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            // Attachment menu button
            PopupMenuButton<String>(
              icon: const Icon(Icons.add_circle_outline),
              tooltip: 'Add attachment',
              onSelected: (value) {
                switch (value) {
                  case 'image':
                    _pickImage();
                    break;
                  case 'camera':
                    _takePhoto();
                    break;
                  case 'file':
                    _pickFile();
                    break;
                  case 'paste':
                    _pasteFromClipboard();
                    break;
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'image',
                  child: ListTile(
                    leading: Icon(Icons.image_outlined),
                    title: Text('Photo Library'),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                  ),
                ),
                const PopupMenuItem(
                  value: 'camera',
                  child: ListTile(
                    leading: Icon(Icons.camera_alt_outlined),
                    title: Text('Take Photo'),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                  ),
                ),
                const PopupMenuItem(
                  value: 'file',
                  child: ListTile(
                    leading: Icon(Icons.attach_file),
                    title: Text('File'),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                  ),
                ),
                const PopupMenuItem(
                  value: 'paste',
                  child: ListTile(
                    leading: Icon(Icons.content_paste),
                    title: Text('Paste'),
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                  ),
                ),
              ],
            ),
            // @ reference button
            IconButton(
              icon: const Icon(Icons.alternate_email),
              tooltip: 'Reference File (@)',
              onPressed: () {
                final text = _textController.text;
                final pos = _textController.selection.baseOffset;
                if (pos >= 0) {
                  _textController.text =
                      '${text.substring(0, pos)}@${text.substring(pos)}';
                  _textController.selection =
                      TextSelection.collapsed(offset: pos + 1);
                } else {
                  _textController.text = '$text@';
                  _textController.selection =
                      TextSelection.collapsed(offset: text.length + 1);
                }
                _focusNode.requestFocus();
              },
            ),
            Expanded(
              child: TextField(
                controller: _textController,
                focusNode: _focusNode,
                maxLines: 5,
                minLines: 1,
                textInputAction: TextInputAction.newline,
                decoration: InputDecoration(
                  hintText: 'Type a message...',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none,
                  ),
                  filled: true,
                  fillColor:
                      Theme.of(context).colorScheme.surfaceContainerHighest,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 4),
            Consumer<ChatProvider>(
              builder: (context, chat, _) {
                return IconButton.filled(
                  icon: chat.isLoading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.send),
                  onPressed: chat.isLoading ? null : _sendMessage,
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  // ── Dialogs ─────────────────────────────────────────────────

  void _showRenameDialog(ChatSession session) {
    final controller = TextEditingController(text: session.name);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename Chat'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Chat Name',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final name = controller.text.trim();
              if (name.isNotEmpty) {
                context.read<ChatProvider>().renameSession(session.id, name);
              }
              Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _showDeleteConfirmDialog(ChatSession session) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Chat'),
        content: Text('Delete "${session.name}"? This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () {
              context.read<ChatProvider>().deleteSession(session.id);
              Navigator.pop(ctx);
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }
}

/// Simple file viewer screen for text and markdown files
class _FileViewerScreen extends StatelessWidget {
  final String filePath;
  const _FileViewerScreen({required this.filePath});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(p.basename(filePath))),
      body: FutureBuilder<String>(
        future: File(filePath).readAsString(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(child: Text('Error: ${snapshot.error}'));
          }
          final ext = p.extension(filePath).toLowerCase();
          if (ext == '.md') {
            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: MarkdownBody(
                data: snapshot.data ?? '',
                selectable: true,
              ),
            );
          }
          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: SelectableText(
              snapshot.data ?? '',
              style: const TextStyle(fontFamily: 'monospace', fontSize: 14),
            ),
          );
        },
      ),
    );
  }
}
