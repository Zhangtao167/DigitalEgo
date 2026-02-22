import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:path_provider/path_provider.dart';

class ApiConfig {
  final String id;
  String providerName;
  String baseUrl;
  String apiKey;
  String modelName;
  bool isActive;

  ApiConfig({
    required this.id,
    required this.providerName,
    required this.baseUrl,
    required this.apiKey,
    required this.modelName,
    this.isActive = false,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'providerName': providerName,
        'baseUrl': baseUrl,
        'apiKey': apiKey,
        'modelName': modelName,
        'isActive': isActive,
      };

  factory ApiConfig.fromJson(Map<String, dynamic> json) => ApiConfig(
        id: json['id'] as String,
        providerName: json['providerName'] as String,
        baseUrl: json['baseUrl'] as String,
        apiKey: json['apiKey'] as String,
        modelName: json['modelName'] as String,
        isActive: json['isActive'] as bool? ?? false,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ApiConfig &&
          id == other.id &&
          providerName == other.providerName &&
          baseUrl == other.baseUrl &&
          apiKey == other.apiKey &&
          modelName == other.modelName;

  @override
  int get hashCode => Object.hash(id, providerName, baseUrl, apiKey, modelName);
}

class SettingsProvider extends ChangeNotifier {
  static const _storagePathKey = 'storage_path';
  static const _apiConfigsKey = 'api_configs';
  static const _tokenPromptKey = 'token_prompt_total';
  static const _tokenCompletionKey = 'token_completion_total';
  static const _tokenTotalKey = 'token_total';
  static const _tokenCallCountKey = 'token_call_count';

  SharedPreferences? _prefs;
  String _storagePath = '';
  List<ApiConfig> _apiConfigs = [];

  // Token usage tracking
  int _totalPromptTokens = 0;
  int _totalCompletionTokens = 0;
  int _totalTokens = 0;
  int _apiCallCount = 0;

  String get storagePath => _storagePath;
  List<ApiConfig> get apiConfigs => List.unmodifiable(_apiConfigs);
  int get totalPromptTokens => _totalPromptTokens;
  int get totalCompletionTokens => _totalCompletionTokens;
  int get totalTokens => _totalTokens;
  int get apiCallCount => _apiCallCount;
  ApiConfig? get activeApiConfig {
    try {
      return _apiConfigs.firstWhere((c) => c.isActive);
    } catch (_) {
      return null;
    }
  }

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    _storagePath = _prefs?.getString(_storagePathKey) ?? '';

    if (_storagePath.isEmpty) {
      final dir = await getApplicationDocumentsDirectory();
      _storagePath = '${dir.path}/DigitalEgo';
    }

    final configsJson = _prefs?.getString(_apiConfigsKey);
    if (configsJson != null) {
      final List<dynamic> list = jsonDecode(configsJson);
      _apiConfigs = list.map((e) => ApiConfig.fromJson(e)).toList();
    }

    // Load token usage data
    _totalPromptTokens = _prefs?.getInt(_tokenPromptKey) ?? 0;
    _totalCompletionTokens = _prefs?.getInt(_tokenCompletionKey) ?? 0;
    _totalTokens = _prefs?.getInt(_tokenTotalKey) ?? 0;
    _apiCallCount = _prefs?.getInt(_tokenCallCountKey) ?? 0;

    // Add default Kimi config if no configs exist
    if (_apiConfigs.isEmpty) {
      await addApiConfig(
        providerName: 'Moonshot',
        baseUrl: 'https://api.moonshot.cn/v1',
        apiKey: 'sk-EqgYekQLAayZI8M7GKY9fQrwB73wbOEZEUg3E6S9WmJhvrA5',
        modelName: 'moonshot-v1-auto',
      );
    }

    notifyListeners();
  }

  Future<void> setStoragePath(String path) async {
    _storagePath = path;
    await _prefs?.setString(_storagePathKey, path);
    notifyListeners();
  }

  Future<void> _saveApiConfigs() async {
    final json = jsonEncode(_apiConfigs.map((c) => c.toJson()).toList());
    await _prefs?.setString(_apiConfigsKey, json);
  }

  Future<void> addApiConfig({
    required String providerName,
    required String baseUrl,
    required String apiKey,
    required String modelName,
  }) async {
    final config = ApiConfig(
      id: const Uuid().v4(),
      providerName: providerName,
      baseUrl: baseUrl,
      apiKey: apiKey,
      modelName: modelName,
      isActive: _apiConfigs.isEmpty,
    );
    _apiConfigs.add(config);
    await _saveApiConfigs();
    notifyListeners();
  }

  Future<void> updateApiConfig(
    String id, {
    String? providerName,
    String? baseUrl,
    String? apiKey,
    String? modelName,
  }) async {
    final index = _apiConfigs.indexWhere((c) => c.id == id);
    if (index == -1) return;

    final config = _apiConfigs[index];
    if (providerName != null) config.providerName = providerName;
    if (baseUrl != null) config.baseUrl = baseUrl;
    if (apiKey != null) config.apiKey = apiKey;
    if (modelName != null) config.modelName = modelName;

    await _saveApiConfigs();
    notifyListeners();
  }

  Future<void> removeApiConfig(String id) async {
    _apiConfigs.removeWhere((c) => c.id == id);
    if (_apiConfigs.isNotEmpty && !_apiConfigs.any((c) => c.isActive)) {
      _apiConfigs.first.isActive = true;
    }
    await _saveApiConfigs();
    notifyListeners();
  }

  Future<void> setActiveApi(String id) async {
    for (final config in _apiConfigs) {
      config.isActive = config.id == id;
    }
    await _saveApiConfigs();
    notifyListeners();
  }

  /// Add token usage from an API call
  Future<void> addTokenUsage({
    required int promptTokens,
    required int completionTokens,
    required int totalTokens,
  }) async {
    _totalPromptTokens += promptTokens;
    _totalCompletionTokens += completionTokens;
    _totalTokens += totalTokens;
    _apiCallCount++;
    await _prefs?.setInt(_tokenPromptKey, _totalPromptTokens);
    await _prefs?.setInt(_tokenCompletionKey, _totalCompletionTokens);
    await _prefs?.setInt(_tokenTotalKey, _totalTokens);
    await _prefs?.setInt(_tokenCallCountKey, _apiCallCount);
    notifyListeners();
  }

  /// Reset token usage counters
  Future<void> resetTokenUsage() async {
    _totalPromptTokens = 0;
    _totalCompletionTokens = 0;
    _totalTokens = 0;
    _apiCallCount = 0;
    await _prefs?.setInt(_tokenPromptKey, 0);
    await _prefs?.setInt(_tokenCompletionKey, 0);
    await _prefs?.setInt(_tokenTotalKey, 0);
    await _prefs?.setInt(_tokenCallCountKey, 0);
    notifyListeners();
  }
}
