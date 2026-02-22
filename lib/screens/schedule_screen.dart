import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:intl/intl.dart';
import '../providers/schedule_provider.dart';
import '../providers/settings_provider.dart';

class ScheduleScreen extends StatefulWidget {
  const ScheduleScreen({super.key});

  @override
  State<ScheduleScreen> createState() => _ScheduleScreenState();
}

class _ScheduleScreenState extends State<ScheduleScreen> {
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final settings = context.watch<SettingsProvider>();
    if (!_initialized && settings.storagePath.isNotEmpty) {
      _initialized = true;
      context.read<ScheduleProvider>().init(settings.storagePath);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Consumer<ScheduleProvider>(
          builder: (context, schedule, _) {
            final dateStr =
                DateFormat('yyyy-MM-dd (EEEE)').format(schedule.selectedDate);
            return GestureDetector(
              onTap: () => _pickDate(context),
              child: Text(dateStr, style: const TextStyle(fontSize: 16)),
            );
          },
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.chevron_left),
            onPressed: () => _changeDay(-1),
          ),
          IconButton(
            icon: const Icon(Icons.today),
            tooltip: 'Today',
            onPressed: () {
              context.read<ScheduleProvider>().selectDate(DateTime.now());
            },
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right),
            onPressed: () => _changeDay(1),
          ),
        ],
      ),
      body: Consumer<ScheduleProvider>(
        builder: (context, schedule, _) {
          if (schedule.isLoading) {
            return const Center(child: CircularProgressIndicator());
          }

          final items = schedule.currentDaySchedule?.items ?? [];

          if (items.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.event_available,
                    size: 64,
                    color: Theme.of(context).colorScheme.outline,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'No schedule for this day',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          color: Theme.of(context).colorScheme.outline,
                        ),
                  ),
                ],
              ),
            );
          }

          return ReorderableListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            onReorder: (oldIndex, newIndex) {
              schedule.reorderItems(oldIndex, newIndex);
            },
            itemBuilder: (context, index) {
              final item = items[index];
              return _buildScheduleItem(context, schedule, item, index);
            },
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _showAddItemDialog(context),
        child: const Icon(Icons.add),
      ),
    );
  }

  Widget _buildScheduleItem(
      BuildContext context, ScheduleProvider schedule, ScheduleItem item, int index) {
    return Dismissible(
      key: ValueKey('schedule_${item.title}_${item.time}_$index'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 16),
        color: Theme.of(context).colorScheme.error,
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      onDismissed: (_) => schedule.removeItem(index),
      child: Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: ListTile(
          leading: Checkbox(
            value: item.isCompleted,
            onChanged: (_) => schedule.toggleItemComplete(index),
          ),
          title: Text(
            item.title,
            style: item.isCompleted
                ? const TextStyle(decoration: TextDecoration.lineThrough)
                : null,
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (item.time != null && item.time!.isNotEmpty)
                Row(
                  children: [
                    Icon(Icons.access_time,
                        size: 14,
                        color: Theme.of(context).colorScheme.primary),
                    const SizedBox(width: 4),
                    Text(item.time!),
                  ],
                ),
              if (item.location != null && item.location!.isNotEmpty)
                Row(
                  children: [
                    Icon(Icons.location_on,
                        size: 14,
                        color: Theme.of(context).colorScheme.primary),
                    const SizedBox(width: 4),
                    Text(item.location!),
                  ],
                ),
              if (item.description != null && item.description!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    item.description!,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ],
          ),
          trailing: IconButton(
            icon: const Icon(Icons.edit, size: 20),
            onPressed: () => _showEditItemDialog(context, item, index),
          ),
        ),
      ),
    );
  }

  void _changeDay(int delta) {
    final schedule = context.read<ScheduleProvider>();
    final newDate = schedule.selectedDate.add(Duration(days: delta));
    schedule.selectDate(newDate);
  }

  Future<void> _pickDate(BuildContext context) async {
    final schedule = context.read<ScheduleProvider>();
    final picked = await showDatePicker(
      context: context,
      initialDate: schedule.selectedDate,
      firstDate: DateTime.now().subtract(const Duration(days: 365 * 3)),
      lastDate: DateTime.now().add(const Duration(days: 365 * 5)),
    );
    if (picked != null) {
      schedule.selectDate(picked);
    }
  }

  void _showAddItemDialog(BuildContext context) {
    _showItemFormDialog(context, null, null);
  }

  void _showEditItemDialog(
      BuildContext context, ScheduleItem item, int index) {
    _showItemFormDialog(context, item, index);
  }

  void _showItemFormDialog(
      BuildContext context, ScheduleItem? existing, int? index) {
    final titleController =
        TextEditingController(text: existing?.title ?? '');
    final timeController =
        TextEditingController(text: existing?.time ?? '');
    final locationController =
        TextEditingController(text: existing?.location ?? '');
    final descController =
        TextEditingController(text: existing?.description ?? '');

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? 'Add Schedule Item' : 'Edit Item'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleController,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Title *',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: timeController,
                decoration: InputDecoration(
                  labelText: 'Time',
                  hintText: 'e.g., 09:00-10:00',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.access_time),
                    onPressed: () async {
                      final time = await showTimePicker(
                        context: ctx,
                        initialTime: TimeOfDay.now(),
                      );
                      if (time != null && ctx.mounted) {
                        timeController.text = time.format(ctx);
                      }
                    },
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: locationController,
                decoration: const InputDecoration(
                  labelText: 'Location',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: descController,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Description',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final title = titleController.text.trim();
              if (title.isEmpty) return;

              final newItem = ScheduleItem(
                title: title,
                time: timeController.text.trim(),
                location: locationController.text.trim(),
                description: descController.text.trim(),
                isCompleted: existing?.isCompleted ?? false,
              );

              final schedule = context.read<ScheduleProvider>();
              if (index != null) {
                schedule.updateItem(index, newItem);
              } else {
                schedule.addItem(newItem);
              }
              Navigator.pop(ctx);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}
