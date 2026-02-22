import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:intl/intl.dart';

class ScheduleItem {
  String title;
  String? description;
  String? time;
  String? location;
  bool isCompleted;

  ScheduleItem({
    required this.title,
    this.description,
    this.time,
    this.location,
    this.isCompleted = false,
  });

  String toMarkdown() {
    final buffer = StringBuffer();
    buffer.write('- [${isCompleted ? 'x' : ' '}] ');
    if (time != null && time!.isNotEmpty) {
      buffer.write('**$time** ');
    }
    buffer.write(title);
    if (location != null && location!.isNotEmpty) {
      buffer.write(' 📍$location');
    }
    if (description != null && description!.isNotEmpty) {
      buffer.write('\n  - $description');
    }
    return buffer.toString();
  }

  factory ScheduleItem.fromMarkdownLine(String line) {
    final trimmed = line.trimLeft();
    bool completed = false;
    String content = trimmed;

    // Parse checkbox
    if (content.startsWith('- [x] ')) {
      completed = true;
      content = content.substring(6);
    } else if (content.startsWith('- [ ] ')) {
      completed = false;
      content = content.substring(6);
    } else if (content.startsWith('- ')) {
      content = content.substring(2);
    }

    // Parse time (bold at start)
    String? time;
    final timeRegex = RegExp(r'^\*\*(.+?)\*\*\s*');
    final timeMatch = timeRegex.firstMatch(content);
    if (timeMatch != null) {
      time = timeMatch.group(1);
      content = content.substring(timeMatch.end);
    }

    // Parse location
    String? location;
    final locIndex = content.indexOf('📍');
    if (locIndex != -1) {
      location = content.substring(locIndex + 2).trim();
      content = content.substring(0, locIndex).trim();
    }

    return ScheduleItem(
      title: content.trim(),
      time: time,
      location: location,
      isCompleted: completed,
    );
  }
}

class DaySchedule {
  final DateTime date;
  List<ScheduleItem> items;

  DaySchedule({required this.date, required this.items});

  String toMarkdown() {
    final dateStr = DateFormat('yyyy-MM-dd').format(date);
    final weekday = DateFormat('EEEE').format(date);
    final buffer = StringBuffer();
    buffer.writeln('# $dateStr ($weekday)');
    buffer.writeln();
    if (items.isEmpty) {
      buffer.writeln('No schedule items for today.');
    } else {
      for (final item in items) {
        buffer.writeln(item.toMarkdown());
      }
    }
    return buffer.toString();
  }

  factory DaySchedule.fromMarkdown(DateTime date, String content) {
    final lines = content.split('\n');
    final items = <ScheduleItem>[];

    for (final line in lines) {
      final trimmed = line.trimLeft();
      if (trimmed.startsWith('# ') || trimmed.isEmpty) continue;
      if (trimmed.startsWith('No schedule')) continue;

      // Indented lines (start with spaces + "- ") are descriptions of the previous item
      final isIndented = line.startsWith('  ') && trimmed.startsWith('- ');
      if (isIndented && items.isNotEmpty) {
        final desc = trimmed.substring(2).trim();
        if (items.last.description != null && items.last.description!.isNotEmpty) {
          items.last.description = '${items.last.description!}\n$desc';
        } else {
          items.last.description = desc;
        }
      } else if (trimmed.startsWith('- [') || trimmed.startsWith('- ')) {
        items.add(ScheduleItem.fromMarkdownLine(trimmed));
      }
    }

    return DaySchedule(date: date, items: items);
  }
}

class ScheduleProvider extends ChangeNotifier {
  String _storagePath = '';
  DateTime _selectedDate = DateTime.now();
  DaySchedule? _currentDaySchedule;
  bool _isLoading = false;

  DateTime get selectedDate => _selectedDate;
  DaySchedule? get currentDaySchedule => _currentDaySchedule;
  bool get isLoading => _isLoading;

  String get _schedulePath => p.join(_storagePath, 'schedules');

  String _scheduleFile(DateTime date) {
    final dateStr = DateFormat('yyyy-MM-dd').format(date);
    return p.join(_schedulePath, '$dateStr.md');
  }

  Future<void> init(String storagePath) async {
    _storagePath = storagePath;
    final dir = Directory(_schedulePath);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    await loadSchedule(_selectedDate);
  }

  Future<void> selectDate(DateTime date) async {
    _selectedDate = date;
    await loadSchedule(date);
  }

  Future<void> loadSchedule(DateTime date) async {
    _isLoading = true;
    notifyListeners();

    final file = File(_scheduleFile(date));
    if (await file.exists()) {
      final content = await file.readAsString();
      _currentDaySchedule = DaySchedule.fromMarkdown(date, content);
    } else {
      _currentDaySchedule = DaySchedule(date: date, items: []);
    }

    _isLoading = false;
    notifyListeners();
  }

  Future<void> _saveSchedule() async {
    if (_currentDaySchedule == null) return;
    final file = File(_scheduleFile(_currentDaySchedule!.date));
    await file.writeAsString(_currentDaySchedule!.toMarkdown());
  }

  Future<void> addItem(ScheduleItem item) async {
    _currentDaySchedule ??=
        DaySchedule(date: _selectedDate, items: []);
    _currentDaySchedule!.items.add(item);
    await _saveSchedule();
    notifyListeners();
  }

  Future<void> updateItem(int index, ScheduleItem item) async {
    if (_currentDaySchedule == null ||
        index >= _currentDaySchedule!.items.length) {
      return;
    }
    _currentDaySchedule!.items[index] = item;
    await _saveSchedule();
    notifyListeners();
  }

  Future<void> toggleItemComplete(int index) async {
    if (_currentDaySchedule == null ||
        index >= _currentDaySchedule!.items.length) {
      return;
    }
    _currentDaySchedule!.items[index].isCompleted =
        !_currentDaySchedule!.items[index].isCompleted;
    await _saveSchedule();
    notifyListeners();
  }

  Future<void> removeItem(int index) async {
    if (_currentDaySchedule == null ||
        index >= _currentDaySchedule!.items.length) {
      return;
    }
    _currentDaySchedule!.items.removeAt(index);
    await _saveSchedule();
    notifyListeners();
  }

  Future<void> reorderItems(int oldIndex, int newIndex) async {
    if (_currentDaySchedule == null) return;
    if (newIndex > oldIndex) newIndex--;
    final item = _currentDaySchedule!.items.removeAt(oldIndex);
    _currentDaySchedule!.items.insert(newIndex, item);
    await _saveSchedule();
    notifyListeners();
  }

  /// Reload the current schedule from disk (used after agent modifies files)
  Future<void> refreshCurrentSchedule() async {
    if (_storagePath.isEmpty) return;
    await loadSchedule(_selectedDate);
  }
}
