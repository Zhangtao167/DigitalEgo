import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/settings_provider.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String? _testingConfigId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
      ),
      body: Consumer<SettingsProvider>(
        builder: (context, settings, child) {
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              // Storage Path Section
              _buildSectionHeader(context, 'Storage'),
              _buildStoragePathTile(context, settings),
              const SizedBox(height: 24),

              // LLM API Configuration Section
              _buildSectionHeader(context, 'LLM API Configuration'),
              _buildApiConfigList(context, settings),
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                onPressed: () => _showAddApiDialog(context, settings),
                icon: const Icon(Icons.add),
                label: const Text('Add API Provider'),
              ),
              const SizedBox(height: 24),

              // Active Model Section
              _buildSectionHeader(context, 'Active Model'),
              _buildActiveModelSelector(context, settings),
              const SizedBox(height: 24),

              // Token Usage Section
              _buildSectionHeader(context, 'Token Usage'),
              _buildTokenUsageCard(context, settings),
              const SizedBox(height: 24),

              // About Section
              _buildSectionHeader(context, 'About'),
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: const Text('Digital Ego'),
                subtitle: const Text('Version 0.1.0'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSectionHeader(BuildContext context, String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.bold,
            ),
      ),
    );
  }

  Widget _buildStoragePathTile(BuildContext context, SettingsProvider settings) {
    return Card(
      child: ListTile(
        leading: const Icon(Icons.folder),
        title: const Text('Data Storage Path'),
        subtitle: Text(
          settings.storagePath.isEmpty
              ? 'Not set (using default)'
              : settings.storagePath,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: const Icon(Icons.edit),
        onTap: () => _showStoragePathDialog(context, settings),
      ),
    );
  }

  Widget _buildApiConfigList(BuildContext context, SettingsProvider settings) {
    if (settings.apiConfigs.isEmpty) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('No API providers configured. Add one to get started.'),
        ),
      );
    }

    return Column(
      children: settings.apiConfigs.map((config) {
        final isTesting = _testingConfigId == config.id;
        return Card(
          child: Column(
            children: [
              ListTile(
                leading: Icon(
                  Icons.api,
                  color: config.isActive
                      ? Theme.of(context).colorScheme.primary
                      : null,
                ),
                title: Text(config.providerName),
                subtitle: Text(
                  '${config.modelName} ${config.isActive ? "(Active)" : ""}',
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isTesting)
                      const SizedBox(
                        width: 20, height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    else
                      IconButton(
                        icon: const Icon(Icons.wifi_tethering, size: 20),
                        tooltip: 'Test Connection',
                        onPressed: () => _testApiConnection(context, config),
                      ),
                    PopupMenuButton<String>(
                      onSelected: (value) {
                        switch (value) {
                          case 'activate':
                            settings.setActiveApi(config.id);
                            break;
                          case 'edit':
                            _showEditApiDialog(context, settings, config);
                            break;
                          case 'delete':
                            settings.removeApiConfig(config.id);
                            break;
                        }
                      },
                      itemBuilder: (context) => [
                        const PopupMenuItem(
                          value: 'activate',
                          child: Text('Set as Active'),
                        ),
                        const PopupMenuItem(
                          value: 'edit',
                          child: Text('Edit'),
                        ),
                        const PopupMenuItem(
                          value: 'delete',
                          child: Text('Delete'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _buildActiveModelSelector(
      BuildContext context, SettingsProvider settings) {
    final active = settings.activeApiConfig;
    if (active == null) {
      return const Card(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: Text('No active API configured.'),
        ),
      );
    }

    return Card(
      child: ListTile(
        leading: const Icon(Icons.smart_toy),
        title: Text(active.providerName),
        subtitle: Text('Model: ${active.modelName}'),
        trailing: Icon(
          Icons.check_circle,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }

  Widget _buildTokenUsageCard(BuildContext context, SettingsProvider settings) {
    String formatNumber(int n) {
      if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(1)}M';
      if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}K';
      return n.toString();
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.token_outlined, color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 12),
                Text('API Usage Statistics',
                    style: Theme.of(context).textTheme.titleSmall),
                const Spacer(),
                TextButton.icon(
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('Reset'),
                  onPressed: () {
                    showDialog(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Reset Token Usage'),
                        content: const Text('Reset all token usage counters to zero?'),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx),
                            child: const Text('Cancel'),
                          ),
                          FilledButton(
                            onPressed: () {
                              settings.resetTokenUsage();
                              Navigator.pop(ctx);
                            },
                            child: const Text('Reset'),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ),
            const Divider(),
            _buildUsageRow(context, 'API Calls', settings.apiCallCount.toString()),
            _buildUsageRow(context, 'Prompt Tokens', formatNumber(settings.totalPromptTokens)),
            _buildUsageRow(context, 'Completion Tokens', formatNumber(settings.totalCompletionTokens)),
            _buildUsageRow(context, 'Total Tokens', formatNumber(settings.totalTokens)),
          ],
        ),
      ),
    );
  }

  Widget _buildUsageRow(BuildContext context, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodyMedium),
          Text(value,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    fontFamily: 'monospace',
                  )),
        ],
      ),
    );
  }

  Future<void> _testApiConnection(BuildContext context, ApiConfig config) async {
    setState(() => _testingConfigId = config.id);

    try {
      final isGemini = config.baseUrl.contains('generativelanguage.googleapis.com');
      final client = HttpClient();
      client.connectionTimeout = const Duration(seconds: 15);

      try {
        HttpClientRequest request;
        if (isGemini) {
          final url =
              '${config.baseUrl}/models/${config.modelName}:generateContent?key=${config.apiKey}';
          request = await client.postUrl(Uri.parse(url));
          request.headers.set('Content-Type', 'application/json');
          request.add(utf8.encode(jsonEncode({
            'contents': [
              {
                'parts': [
                  {'text': 'Hi'}
                ]
              }
            ],
            'generationConfig': {'maxOutputTokens': 10},
          })));
        } else {
          request = await client.postUrl(
            Uri.parse('${config.baseUrl}/chat/completions'),
          );
          request.headers.set('Content-Type', 'application/json');
          request.headers.set('Authorization', 'Bearer ${config.apiKey}');
          request.add(utf8.encode(jsonEncode({
            'model': config.modelName,
            'messages': [
              {'role': 'user', 'content': 'Hi'}
            ],
            'max_tokens': 10,
          })));
        }

        final response =
            await request.close().timeout(const Duration(seconds: 15));

        if (!context.mounted) return;
        if (response.statusCode == 200) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('${config.providerName}: Connection OK'),
              backgroundColor: Colors.green,
            ),
          );
        } else {
          final body = await response.transform(utf8.decoder).join();
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('${config.providerName}: Error ${response.statusCode}'),
              backgroundColor: Colors.red,
              action: SnackBarAction(
                label: 'Details',
                textColor: Colors.white,
                onPressed: () {
                  showDialog(
                    context: context,
                    builder: (_) => AlertDialog(
                      title: const Text('API Error'),
                      content: SelectableText(body.length > 500
                          ? body.substring(0, 500)
                          : body),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('OK'),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          );
        }
      } finally {
        client.close();
      }
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${config.providerName}: $e'),
          backgroundColor: Colors.red,
        ),
      );
    }

    if (mounted) {
      setState(() => _testingConfigId = null);
    }
  }

  void _showStoragePathDialog(
      BuildContext context, SettingsProvider settings) {
    final controller = TextEditingController(text: settings.storagePath);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Storage Path'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(
            labelText: 'Path',
            hintText: 'Leave empty for default',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              settings.setStoragePath(controller.text.trim());
              Navigator.pop(context);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _showAddApiDialog(BuildContext context, SettingsProvider settings) {
    _showApiFormDialog(context, settings, null);
  }

  void _showEditApiDialog(
      BuildContext context, SettingsProvider settings, ApiConfig config) {
    _showApiFormDialog(context, settings, config);
  }

  void _showApiFormDialog(
      BuildContext context, SettingsProvider settings, ApiConfig? existing) {
    final providerController =
        TextEditingController(text: existing?.providerName ?? '');
    final urlController =
        TextEditingController(text: existing?.baseUrl ?? '');
    final apiKeyController =
        TextEditingController(text: existing?.apiKey ?? '');
    final modelController =
        TextEditingController(text: existing?.modelName ?? '');

    String selectedProvider = existing?.providerName ?? 'Custom';
    bool obscureApiKey = true;
    final providers = [
      'OpenAI',
      'Anthropic',
      'Google',
      'DeepSeek',
      'Qwen',
      'Zhipu',
      'Moonshot',
      'Custom',
    ];

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(existing == null ? 'Add API Provider' : 'Edit API Provider'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: providers.contains(selectedProvider)
                      ? selectedProvider
                      : 'Custom',
                  decoration: const InputDecoration(
                    labelText: 'Provider',
                    border: OutlineInputBorder(),
                  ),
                  items: providers
                      .map((p) => DropdownMenuItem(value: p, child: Text(p)))
                      .toList(),
                  onChanged: (value) {
                    setDialogState(() {
                      selectedProvider = value ?? 'Custom';
                      providerController.text = selectedProvider;
                      // Auto-fill base URL for known providers
                      switch (selectedProvider) {
                        case 'OpenAI':
                          urlController.text =
                              'https://api.openai.com/v1';
                          break;
                        case 'Anthropic':
                          urlController.text =
                              'https://api.anthropic.com/v1';
                          break;
                        case 'Google':
                          urlController.text =
                              'https://generativelanguage.googleapis.com/v1beta';
                          break;
                        case 'DeepSeek':
                          urlController.text =
                              'https://api.deepseek.com/v1';
                          break;
                        case 'Qwen':
                          urlController.text =
                              'https://dashscope.aliyuncs.com/compatible-mode/v1';
                          break;
                        case 'Zhipu':
                          urlController.text =
                              'https://open.bigmodel.cn/api/paas/v4';
                          break;
                        case 'Moonshot':
                          urlController.text =
                              'https://api.moonshot.cn/v1';
                          break;
                        default:
                          urlController.text = '';
                      }
                    });
                  },
                ),
                const SizedBox(height: 12),
                if (selectedProvider == 'Custom')
                  TextField(
                    controller: providerController,
                    decoration: const InputDecoration(
                      labelText: 'Provider Name',
                      border: OutlineInputBorder(),
                    ),
                  ),
                if (selectedProvider == 'Custom') const SizedBox(height: 12),
                TextField(
                  controller: urlController,
                  decoration: const InputDecoration(
                    labelText: 'Base URL',
                    hintText: 'https://api.example.com/v1',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: apiKeyController,
                  decoration: InputDecoration(
                    labelText: 'API Key',
                    border: const OutlineInputBorder(),
                    suffixIcon: IconButton(
                      icon: Icon(obscureApiKey
                          ? Icons.visibility_off
                          : Icons.visibility),
                      onPressed: () =>
                          setDialogState(() => obscureApiKey = !obscureApiKey),
                    ),
                  ),
                  obscureText: obscureApiKey,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: modelController,
                  decoration: const InputDecoration(
                    labelText: 'Model Name',
                    hintText: 'e.g., gpt-4o, claude-sonnet-4-20250514',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final name = selectedProvider == 'Custom'
                    ? providerController.text.trim()
                    : selectedProvider;
                if (name.isEmpty ||
                    urlController.text.trim().isEmpty ||
                    apiKeyController.text.trim().isEmpty ||
                    modelController.text.trim().isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Please fill all fields')),
                  );
                  return;
                }

                // Validate URL format
                final url = Uri.tryParse(urlController.text.trim());
                if (url == null || !url.hasScheme || !url.host.contains('.')) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                        content: Text('Invalid URL. Use format: https://api.example.com/v1')),
                  );
                  return;
                }

                if (existing != null) {
                  settings.updateApiConfig(
                    existing.id,
                    providerName: name,
                    baseUrl: urlController.text.trim(),
                    apiKey: apiKeyController.text.trim(),
                    modelName: modelController.text.trim(),
                  );
                } else {
                  settings.addApiConfig(
                    providerName: name,
                    baseUrl: urlController.text.trim(),
                    apiKey: apiKeyController.text.trim(),
                    modelName: modelController.text.trim(),
                  );
                }
                Navigator.pop(context);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }
}
