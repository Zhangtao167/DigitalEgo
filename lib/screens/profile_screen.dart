import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import 'package:provider/provider.dart';
import 'package:path/path.dart' as p;
import 'package:read_pdf_text/read_pdf_text.dart';
import '../providers/settings_provider.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  String _currentPath = '';
  List<FileSystemEntity> _entries = [];
  bool _isLoading = false;

  // Profile card data
  Map<String, String> _profileData = {};
  bool _profileLoading = false;

  static const _profileCategories = {
    'basic_info.md': ('Basic Info', Icons.person),
    'personality.md': ('Personality', Icons.psychology),
    'interests.md': ('Interests', Icons.favorite),
    'skills.md': ('Skills', Icons.build),
    'experiences.md': ('Experiences', Icons.timeline),
    'health.md': ('Health', Icons.health_and_safety),
    'goals.md': ('Goals', Icons.flag),
    'relationships.md': ('Relationships', Icons.people),
  };

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_currentPath.isEmpty) {
      final settings = context.watch<SettingsProvider>();
      if (settings.storagePath.isNotEmpty) {
        _navigateTo(settings.storagePath);
        _loadProfileData(settings.storagePath);
      }
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadProfileData(String storagePath) async {
    setState(() => _profileLoading = true);
    final profileDir = Directory(p.join(storagePath, 'profile'));
    final data = <String, String>{};

    if (await profileDir.exists()) {
      for (final entry in _profileCategories.entries) {
        final file = File(p.join(profileDir.path, entry.key));
        if (await file.exists()) {
          data[entry.key] = await file.readAsString();
        }
      }
    }

    if (mounted) {
      setState(() {
        _profileData = data;
        _profileLoading = false;
      });
    }
  }

  Future<void> _navigateTo(String path) async {
    setState(() => _isLoading = true);

    final dir = Directory(path);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }

    final entries = await dir.list().toList();
    entries.sort((a, b) {
      final aIsDir = a is Directory;
      final bIsDir = b is Directory;
      if (aIsDir != bIsDir) return aIsDir ? -1 : 1;
      return p.basename(a.path).toLowerCase().compareTo(
            p.basename(b.path).toLowerCase(),
          );
    });

    setState(() {
      _currentPath = path;
      _entries = entries;
      _isLoading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final rootPath = context.read<SettingsProvider>().storagePath;
    final isRoot = _currentPath == rootPath;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Profile'),
        leading: _tabController.index == 1 && !isRoot
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => _navigateTo(p.dirname(_currentPath)),
              )
            : null,
        actions: [
          if (_tabController.index == 0)
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'Refresh',
              onPressed: () =>
                  _loadProfileData(context.read<SettingsProvider>().storagePath),
            ),
          if (_tabController.index == 1) ...[
            IconButton(
              icon: const Icon(Icons.home),
              tooltip: 'Go to root',
              onPressed: () => _navigateTo(rootPath),
            ),
            IconButton(
              icon: const Icon(Icons.create_new_folder_outlined),
              tooltip: 'New Folder',
              onPressed: () => _showNewFolderDialog(),
            ),
          ],
        ],
        bottom: TabBar(
          controller: _tabController,
          onTap: (_) => setState(() {}),
          tabs: const [
            Tab(icon: Icon(Icons.person_outline), text: 'My Profile'),
            Tab(icon: Icon(Icons.folder_outlined), text: 'Files'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildProfileView(),
          _buildFileBrowserView(rootPath),
        ],
      ),
    );
  }

  // ── Profile Cards View ────────────────────────────────────────

  Widget _buildProfileView() {
    if (_profileLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_profileData.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.person_add_outlined,
                  size: 64, color: Theme.of(context).colorScheme.outline),
              const SizedBox(height: 16),
              Text(
                'No profile data yet',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: Theme.of(context).colorScheme.outline,
                    ),
              ),
              const SizedBox(height: 8),
              Text(
                'Chat with Digital Ego to automatically build your profile. '
                'Share your interests, skills, and goals through conversation.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.outline,
                    ),
              ),
            ],
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: () =>
          _loadProfileData(context.read<SettingsProvider>().storagePath),
      child: ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: _profileCategories.length,
        itemBuilder: (context, index) {
          final entry = _profileCategories.entries.elementAt(index);
          final fileName = entry.key;
          final (label, icon) = entry.value;
          final content = _profileData[fileName];

          if (content == null || content.trim().isEmpty) {
            return const SizedBox.shrink();
          }

          return _buildProfileCard(label, icon, content, fileName);
        },
      ),
    );
  }

  Widget _buildProfileCard(
      String title, IconData icon, String content, String fileName) {
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
        title: Text(title,
            style: const TextStyle(fontWeight: FontWeight.w600)),
        initiallyExpanded: true,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                MarkdownBody(
                  data: _cleanMarkdownContent(content),
                  selectable: true,
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    icon: const Icon(Icons.edit_outlined, size: 16),
                    label: const Text('Edit'),
                    onPressed: () => _editProfileFile(fileName),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Remove the first heading if it's just the category name
  String _cleanMarkdownContent(String content) {
    final lines = content.split('\n');
    if (lines.isNotEmpty && lines.first.startsWith('#')) {
      return lines.skip(1).join('\n').trim();
    }
    return content.trim();
  }

  void _editProfileFile(String fileName) {
    final storagePath = context.read<SettingsProvider>().storagePath;
    final filePath = p.join(storagePath, 'profile', fileName);
    final content = _profileData[fileName] ?? '';
    final controller = TextEditingController(text: content);

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(
            title: Text('Edit ${fileName.replaceAll('.md', '').replaceAll('_', ' ')}'),
            actions: [
              IconButton(
                icon: const Icon(Icons.save),
                onPressed: () async {
                  await File(filePath).writeAsString(controller.text);
                  if (mounted) {
                    _loadProfileData(storagePath);
                    Navigator.pop(context);
                  }
                },
              ),
            ],
          ),
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: TextField(
              controller: controller,
              maxLines: null,
              expands: true,
              textAlignVertical: TextAlignVertical.top,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                hintText: 'Write in Markdown...',
              ),
              style: const TextStyle(fontFamily: 'monospace', fontSize: 14),
            ),
          ),
        ),
      ),
    );
  }

  // ── File Browser View ─────────────────────────────────────────

  Widget _buildFileBrowserView(String rootPath) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: Text(
            _currentPath.replaceFirst(rootPath, '~'),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  fontFamily: 'monospace',
                ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Expanded(
          child: _isLoading
              ? const Center(child: CircularProgressIndicator())
              : _entries.isEmpty
                  ? Center(
                      child: Text(
                        'Empty folder',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.outline,
                        ),
                      ),
                    )
                  : ListView.builder(
                      itemCount: _entries.length,
                      itemBuilder: (context, index) {
                        return _buildEntry(_entries[index]);
                      },
                    ),
        ),
      ],
    );
  }

  Widget _buildEntry(FileSystemEntity entity) {
    final name = p.basename(entity.path);
    final isDir = entity is Directory;
    final ext = isDir ? '' : p.extension(name).toLowerCase();

    IconData icon;
    if (isDir) {
      icon = Icons.folder;
    } else if (['.md', '.txt'].contains(ext)) {
      icon = Icons.description;
    } else if (['.jpg', '.jpeg', '.png', '.gif', '.webp'].contains(ext)) {
      icon = Icons.image;
    } else if (['.json'].contains(ext)) {
      icon = Icons.data_object;
    } else if (['.mp3', '.wav', '.m4a'].contains(ext)) {
      icon = Icons.audiotrack;
    } else if (['.mp4', '.mov', '.avi'].contains(ext)) {
      icon = Icons.videocam;
    } else if (['.pdf'].contains(ext)) {
      icon = Icons.picture_as_pdf;
    } else {
      icon = Icons.insert_drive_file;
    }

    return ListTile(
      leading: Icon(
        icon,
        color: isDir ? Theme.of(context).colorScheme.primary : null,
      ),
      title: Text(name),
      subtitle: isDir ? null : _buildFileSizeSubtitle(entity as File),
      trailing: PopupMenuButton<String>(
        onSelected: (value) => _handleEntryAction(value, entity),
        itemBuilder: (_) => [
          if (isDir)
            const PopupMenuItem(value: 'open', child: Text('Open')),
          if (!isDir)
            const PopupMenuItem(value: 'view', child: Text('View')),
          const PopupMenuItem(value: 'rename', child: Text('Rename')),
          const PopupMenuItem(value: 'delete', child: Text('Delete')),
        ],
      ),
      onTap: () {
        if (isDir) {
          _navigateTo(entity.path);
        } else {
          _viewFile(entity as File);
        }
      },
    );
  }

  Widget _buildFileSizeSubtitle(File file) {
    return FutureBuilder<int>(
      future: file.length(),
      builder: (context, snapshot) {
        if (!snapshot.hasData) return const SizedBox.shrink();
        final bytes = snapshot.data!;
        String size;
        if (bytes < 1024) {
          size = '$bytes B';
        } else if (bytes < 1024 * 1024) {
          size = '${(bytes / 1024).toStringAsFixed(1)} KB';
        } else {
          size = '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
        }
        return Text(size);
      },
    );
  }

  void _handleEntryAction(String action, FileSystemEntity entity) {
    switch (action) {
      case 'open':
        _navigateTo(entity.path);
        break;
      case 'view':
        _viewFile(entity as File);
        break;
      case 'rename':
        _showRenameDialog(entity);
        break;
      case 'delete':
        _showDeleteDialog(entity);
        break;
    }
  }

  void _viewFile(File file) {
    final ext = p.extension(file.path).toLowerCase();
    if (['.md', '.txt', '.json', '.csv'].contains(ext)) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => _FileViewerScreen(filePath: file.path),
        ),
      );
    } else if (['.jpg', '.jpeg', '.png', '.gif', '.webp'].contains(ext)) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => _ImageViewerScreen(file: file),
        ),
      );
    } else if (ext == '.pdf') {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => _PdfViewerScreen(file: file),
        ),
      );
    } else if (['.mp4', '.mov', '.avi', '.mp3', '.wav', '.m4a', '.aac'].contains(ext)) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => _MediaInfoScreen(file: file),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Cannot preview .$ext files')),
      );
    }
  }

  // ── Dialogs ─────────────────────────────────────────────────

  void _showNewFolderDialog() {
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('New Folder'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Folder Name',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final name = controller.text.trim();
              if (name.isNotEmpty) {
                await Directory(p.join(_currentPath, name))
                    .create(recursive: true);
                _navigateTo(_currentPath);
              }
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Create'),
          ),
        ],
      ),
    );
  }

  void _showRenameDialog(FileSystemEntity entity) {
    final controller =
        TextEditingController(text: p.basename(entity.path));
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rename'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'New Name',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final newName = controller.text.trim();
              if (newName.isNotEmpty) {
                final newPath = p.join(p.dirname(entity.path), newName);
                await entity.rename(newPath);
                _navigateTo(_currentPath);
              }
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Rename'),
          ),
        ],
      ),
    );
  }

  void _showDeleteDialog(FileSystemEntity entity) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete'),
        content:
            Text('Delete "${p.basename(entity.path)}"? This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () async {
              await entity.delete(recursive: true);
              _navigateTo(_currentPath);
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Delete'),
          ),
        ],
      ),
    );
  }
}

class _FileViewerScreen extends StatefulWidget {
  final String filePath;
  const _FileViewerScreen({required this.filePath});

  @override
  State<_FileViewerScreen> createState() => _FileViewerScreenState();
}

class _FileViewerScreenState extends State<_FileViewerScreen> {
  bool _isEditing = false;
  String _content = '';
  bool _loading = true;
  late TextEditingController _editController;

  @override
  void initState() {
    super.initState();
    _editController = TextEditingController();
    _loadContent();
  }

  @override
  void dispose() {
    _editController.dispose();
    super.dispose();
  }

  Future<void> _loadContent() async {
    try {
      final content = await File(widget.filePath).readAsString();
      if (mounted) {
        setState(() {
          _content = content;
          _editController.text = content;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _content = 'Error: $e';
          _loading = false;
        });
      }
    }
  }

  Future<void> _saveContent() async {
    await File(widget.filePath).writeAsString(_editController.text);
    if (mounted) {
      setState(() {
        _content = _editController.text;
        _isEditing = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('File saved')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final ext = p.extension(widget.filePath).toLowerCase();
    final isEditable = ['.md', '.txt', '.json', '.csv'].contains(ext);

    return Scaffold(
      appBar: AppBar(
        title: Text(p.basename(widget.filePath)),
        actions: [
          if (isEditable && !_isEditing)
            IconButton(
              icon: const Icon(Icons.edit),
              tooltip: 'Edit',
              onPressed: () => setState(() => _isEditing = true),
            ),
          if (_isEditing) ...[
            IconButton(
              icon: const Icon(Icons.close),
              tooltip: 'Cancel',
              onPressed: () => setState(() {
                _editController.text = _content;
                _isEditing = false;
              }),
            ),
            IconButton(
              icon: const Icon(Icons.save),
              tooltip: 'Save',
              onPressed: _saveContent,
            ),
          ],
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _isEditing
              ? Padding(
                  padding: const EdgeInsets.all(16),
                  child: TextField(
                    controller: _editController,
                    maxLines: null,
                    expands: true,
                    textAlignVertical: TextAlignVertical.top,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      hintText: 'Edit file content...',
                    ),
                    style: const TextStyle(
                        fontFamily: 'monospace', fontSize: 14),
                  ),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: ext == '.md'
                      ? MarkdownBody(data: _content, selectable: true)
                      : SelectableText(
                          _content,
                          style: const TextStyle(
                              fontFamily: 'monospace', fontSize: 14),
                        ),
                ),
    );
  }
}

/// Image viewer with zoom/pan support
class _ImageViewerScreen extends StatelessWidget {
  final File file;
  const _ImageViewerScreen({required this.file});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(p.basename(file.path)),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
      ),
      body: Center(
        child: InteractiveViewer(
          minScale: 0.5,
          maxScale: 5.0,
          child: Image.file(
            file,
            fit: BoxFit.contain,
            errorBuilder: (context, error, stackTrace) {
              return Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.broken_image, size: 64, color: Colors.white54),
                    const SizedBox(height: 16),
                    Text(
                      'Failed to load image',
                      style: TextStyle(color: Colors.white54),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// PDF viewer using read_pdf_text for text extraction
class _PdfViewerScreen extends StatefulWidget {
  final File file;
  const _PdfViewerScreen({required this.file});

  @override
  State<_PdfViewerScreen> createState() => _PdfViewerScreenState();
}

class _PdfViewerScreenState extends State<_PdfViewerScreen> {
  List<String>? _pages;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _extractText();
  }

  Future<void> _extractText() async {
    try {
      final pages = await ReadPdfText.getPDFtextPaginated(widget.file.path);
      if (mounted) {
        setState(() {
          _pages = pages;
          _loading = false;
        });
      }
    } catch (e) {
      // Fallback to single text extraction
      try {
        final text = await ReadPdfText.getPDFtext(widget.file.path);
        if (mounted) {
          setState(() {
            _pages = text.isNotEmpty ? [text] : [];
            _loading = false;
          });
        }
      } catch (e2) {
        if (mounted) {
          setState(() {
            _error = 'Could not extract text from PDF.\nThe file may be image-based or corrupted.';
            _loading = false;
          });
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(p.basename(widget.file.path)),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.picture_as_pdf, size: 64, color: Colors.red),
                        const SizedBox(height: 16),
                        Text(
                          _error!,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodyLarge,
                        ),
                      ],
                    ),
                  ),
                )
              : _pages != null && _pages!.isEmpty
                  ? const Center(child: Text('No text content found in PDF.'))
                  : ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: _pages!.length,
                      itemBuilder: (context, index) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (_pages!.length > 1)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Text(
                                  'Page ${index + 1} / ${_pages!.length}',
                                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                        color: Theme.of(context).colorScheme.primary,
                                        fontWeight: FontWeight.bold,
                                      ),
                                ),
                              ),
                            SelectableText(
                              _pages![index],
                              style: const TextStyle(fontSize: 14, height: 1.6),
                            ),
                            if (index < _pages!.length - 1)
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 16),
                                child: Divider(thickness: 2),
                              ),
                          ],
                        );
                      },
                    ),
    );
  }
}

/// Media info screen for video/audio files
class _MediaInfoScreen extends StatelessWidget {
  final File file;
  const _MediaInfoScreen({required this.file});

  String _getMediaType(String ext) {
    if (['.mp4', '.mov', '.avi'].contains(ext)) return 'Video';
    if (['.mp3', '.wav', '.m4a', '.aac'].contains(ext)) return 'Audio';
    return 'Media';
  }

  IconData _getMediaIcon(String ext) {
    if (['.mp4', '.mov', '.avi'].contains(ext)) return Icons.videocam;
    if (['.mp3', '.wav', '.m4a', '.aac'].contains(ext)) return Icons.audiotrack;
    return Icons.insert_drive_file;
  }

  @override
  Widget build(BuildContext context) {
    final name = p.basename(file.path);
    final ext = p.extension(name).toLowerCase();
    final mediaType = _getMediaType(ext);
    final icon = _getMediaIcon(ext);

    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 80, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 24),
              Text(
                name,
                style: Theme.of(context).textTheme.titleMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              FutureBuilder<int>(
                future: file.length(),
                builder: (context, snapshot) {
                  if (!snapshot.hasData) return const SizedBox.shrink();
                  final bytes = snapshot.data!;
                  String size;
                  if (bytes < 1024) {
                    size = '$bytes B';
                  } else if (bytes < 1024 * 1024) {
                    size = '${(bytes / 1024).toStringAsFixed(1)} KB';
                  } else {
                    size = '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
                  }
                  return Text(
                    '$mediaType file  |  ${ext.substring(1).toUpperCase()}  |  $size',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.outline,
                        ),
                  );
                },
              ),
              const SizedBox(height: 32),
              Text(
                'In-app $mediaType playback is not yet supported.\nFile is saved at the path above.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.outline,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
